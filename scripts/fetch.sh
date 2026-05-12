#!/usr/bin/env bash
# getnote-fetch: 把小红书/抖音链接抓成本地 md 素材
#
# 用法: fetch.sh <url>
#
# 成功 (exit 0):
#   stdout 最后一行 = md 文件绝对路径
#   stderr 可能有附加信息（例如 "Already cached"）
#
# 失败 (exit != 0):
#   stderr 输出失败原因
#   退出码：
#     1  用法错误
#     2  域名不在白名单
#     3  未登录 / 依赖缺失
#     4  getnote save 调用失败（含 success=false）
#     5  返回 JSON 中拿不到 note 对象

set -euo pipefail

URL="${1:-}"

if [ -z "$URL" ]; then
  echo "Usage: fetch.sh <url>" >&2
  exit 1
fi

HOST=$(printf '%s' "$URL" | awk -F/ '{print $3}' | awk -F: '{print $1}' | tr '[:upper:]' '[:lower:]')

if [ -z "$HOST" ]; then
  echo "Cannot parse host from URL: $URL" >&2
  exit 2
fi

# 域名白名单 + 推断 platform
PLATFORM=""
case "$HOST" in
  xiaohongshu.com|*.xiaohongshu.com|xhslink.com|*.xhslink.com)
    PLATFORM="xiaohongshu"
    ;;
  douyin.com|*.douyin.com|iesdouyin.com|*.iesdouyin.com)
    PLATFORM="douyin"
    ;;
  *)
    echo "Domain not in whitelist: $HOST" >&2
    echo "Supported: xiaohongshu.com / xhslink.com / douyin.com / iesdouyin.com" >&2
    exit 2
    ;;
esac

if ! command -v getnote >/dev/null 2>&1; then
  echo "getnote CLI not found in PATH" >&2
  exit 3
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "jq not found in PATH (required for JSON parsing)" >&2
  exit 3
fi

if ! getnote auth status 2>&1 | grep -q "Authenticated"; then
  echo "Not authenticated. Run: getnote auth login" >&2
  exit 3
fi

CACHE_DIR="$(pwd)/.cache/getnote"
mkdir -p "$CACHE_DIR"

# URL 规范化：去掉 query 和 fragment，仅用 scheme://host/path 做 cache key
# 小红书的 xsec_token、抖音的分享参数都会过期/变动，按完整 URL 索引会反复 miss
URL_KEY=$(printf '%s' "$URL" | awk -F'[?#]' '{print $1}')
INDEX_FILE="$CACHE_DIR/_index.json"

# URL 索引命中检查（getnote 服务端不按 URL 去重，所以必须客户端自己做）
if [ -f "$INDEX_FILE" ]; then
  CACHED_ID=$(jq -r --arg k "$URL_KEY" '.[$k] // empty' "$INDEX_FILE" 2>/dev/null || true)
  if [ -n "$CACHED_ID" ] && [ -f "$CACHE_DIR/${CACHED_ID}.md" ]; then
    echo "Already cached (by URL)" >&2
    printf '%s\n' "$CACHE_DIR/${CACHED_ID}.md"
    exit 0
  fi
fi

TMP_RAW=$(mktemp)
TMP_NOTE=$(mktemp)
trap 'rm -f "$TMP_RAW" "$TMP_NOTE"' EXIT

if ! getnote save "$URL" -o json > "$TMP_RAW" 2>/dev/null; then
  echo "getnote save failed for: $URL" >&2
  echo "Run manually to debug: getnote save \"$URL\"" >&2
  exit 4
fi

SUCCESS=$(jq -r '.success // false' "$TMP_RAW" 2>/dev/null || echo "false")
if [ "$SUCCESS" != "true" ]; then
  echo "getnote returned success=false:" >&2
  cat "$TMP_RAW" >&2
  exit 4
fi

# 把 .data.note 抽出来到独立文件，后面 jq 不再写 .data.note 前缀
jq '.data.note // empty' "$TMP_RAW" > "$TMP_NOTE"
if [ ! -s "$TMP_NOTE" ]; then
  echo "No .data.note in getnote response:" >&2
  cat "$TMP_RAW" >&2
  exit 5
fi

NOTE_ID=$(jq -r '.id // empty | tostring' "$TMP_NOTE")
if [ -z "$NOTE_ID" ] || [ "$NOTE_ID" = "null" ]; then
  echo "Cannot extract note id:" >&2
  cat "$TMP_NOTE" >&2
  exit 5
fi

MD_PATH="$CACHE_DIR/${NOTE_ID}.md"

if [ -f "$MD_PATH" ]; then
  echo "Already cached" >&2
  printf '%s\n' "$MD_PATH"
  exit 0
fi

# YAML-safe 字符串：用 jq tojson
TITLE_YAML=$(jq -r '(.title // "") | tojson' "$TMP_NOTE")
SOURCE_TITLE_YAML=$(jq -r '((.attachments // [])[0].title // "") | tojson' "$TMP_NOTE")
SOURCE_URL_YAML=$(jq -r '(.web_page.url // (.attachments // [])[0].url // "") | tojson' "$TMP_NOTE")
EXCERPT_YAML=$(jq -r '(.web_page.excerpt // "") | tojson' "$TMP_NOTE")
TAGS_YAML=$(jq -c '[(.tags // [])[].name]' "$TMP_NOTE")

NOTE_TYPE=$(jq -r '.note_type // ""' "$TMP_NOTE")
CREATED_AT=$(jq -r '.created_at // ""' "$TMP_NOTE")
UPDATED_AT=$(jq -r '.updated_at // ""' "$TMP_NOTE")
FETCHED_AT=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

TITLE_TEXT=$(jq -r '.title // ""' "$TMP_NOTE")
AI_CONTENT=$(jq -r '.content // ""' "$TMP_NOTE")
WEB_CONTENT=$(jq -r '.web_page.content // ""' "$TMP_NOTE")

{
  printf -- "---\n"
  printf "title: %s\n"          "$TITLE_YAML"
  printf "source_title: %s\n"   "$SOURCE_TITLE_YAML"
  printf "source_url: %s\n"     "$SOURCE_URL_YAML"
  printf "platform: \"%s\"\n"   "$PLATFORM"
  printf "note_id: \"%s\"\n"    "$NOTE_ID"
  printf "note_type: \"%s\"\n"  "$NOTE_TYPE"
  printf "created_at: \"%s\"\n" "$CREATED_AT"
  printf "updated_at: \"%s\"\n" "$UPDATED_AT"
  printf "fetched_at: \"%s\"\n" "$FETCHED_AT"
  printf "excerpt: %s\n"        "$EXCERPT_YAML"
  printf "tags: %s\n"           "$TAGS_YAML"
  printf -- "---\n\n"

  if [ -n "$TITLE_TEXT" ]; then
    printf "# %s\n\n" "$TITLE_TEXT"
  fi

  if [ -n "$AI_CONTENT" ] && [ "$AI_CONTENT" != "null" ]; then
    printf "## AI 解读\n\n%s\n\n" "$AI_CONTENT"
  fi

  if [ -n "$WEB_CONTENT" ] && [ "$WEB_CONTENT" != "null" ]; then
    printf "## 原文\n\n%s\n" "$WEB_CONTENT"
  fi
} > "$MD_PATH"

# 更新 URL → note_id 索引
if [ -f "$INDEX_FILE" ]; then
  jq --arg k "$URL_KEY" --arg v "$NOTE_ID" '. + {($k): $v}' "$INDEX_FILE" \
    > "${INDEX_FILE}.tmp" && mv "${INDEX_FILE}.tmp" "$INDEX_FILE"
else
  jq -n --arg k "$URL_KEY" --arg v "$NOTE_ID" '{($k): $v}' > "$INDEX_FILE"
fi

printf '%s\n' "$MD_PATH"
