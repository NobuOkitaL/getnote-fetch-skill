# getnote-fetch

把**小红书**和**抖音**的链接通过 [Get笔记 CLI](https://github.com/iswalle/getnote-cli) 抓成本地 markdown 素材文件，给后续的内容创作流程（人写 / AI 写）直接消费。

一句话：**省掉手动复制粘贴小红书/抖音笔记的体力活。**

---

## 它解决什么问题

小红书和抖音对 `curl` / `WebFetch` 这类常规抓取工具有反爬限制，AI Agent 拿不到正文。Get笔记 CLI 走的是 Get笔记的服务端抓取链路，能正常取到：

- **图文**：标题、正文、图片链接、AI 生成的结构化摘要
- **视频**：标题、文案、**完整的口播字幕转写**、AI 生成的结构化摘要

抓到的内容会写成 markdown 文件，落到当前工作目录下的 `.cache/getnote/`，AI 用 `Read` 工具直接读。

---

## 前置准备（必做）

### 1. 安装 Get笔记 CLI

**首选方式**：

```bash
npm install -g @getnote/cli
```

> ⚠️ 如果 `npm install` 在 postinstall 下载 GitHub release 二进制时报 `curl: (35) LibreSSL SSL_connect`（部分国内网络环境会遇到），改用下面的"降级方式"。

**降级方式**（直接拉 release 二进制）：

```bash
# 1. 拉对应平台的二进制（这里以 macOS Apple Silicon 为例，其他平台到 release 页面找）
gh release download v1.1.4 -R iswalle/getnote-cli \
  -p 'getnote-cli_1.1.4_darwin_arm64.tar.gz'

# 2. 解压并放到 PATH
tar -xzf getnote-cli_1.1.4_darwin_arm64.tar.gz
mkdir -p ~/.local/bin
mv getnote ~/.local/bin/
chmod +x ~/.local/bin/getnote

# 3. 确认 ~/.local/bin 在 PATH 里
echo $PATH | tr ':' '\n' | grep -q "$HOME/.local/bin" && echo "OK" || echo "需要把 ~/.local/bin 加到 PATH"
```

其他平台到 [releases 页面](https://github.com/iswalle/getnote-cli/releases) 找对应的 tar.gz。

### 2. 登录 Get笔记

```bash
getnote auth login
```

会自动打开浏览器走 OAuth，完成后回到终端。验证：

```bash
getnote auth status
# 应输出：Authenticated. API key: *********************************************5472
```

> 💡 在 Claude Code 里跑这条命令，请加 `!` 前缀：`! getnote auth login`（让命令在当前会话里执行，输出回到对话上下文）。

### 3. 确认 `jq` 可用

```bash
which jq
```

macOS 一般自带；Linux 装一下：`apt install jq` / `yum install jq`。

---

## 安装这个 Skill

把整个目录放到 Claude Code 的 skills 目录下：

```bash
git clone https://github.com/NobuOkitaL/getnote-fetch-skill.git \
  ~/.claude/skills/getnote-fetch
```

或者下载 zip 解压到 `~/.claude/skills/getnote-fetch/`。

目录结构（参考）：

```
~/.claude/skills/getnote-fetch/
├── SKILL.md
└── scripts/
    └── fetch.sh
```

下次启动 Claude Code 会自动识别。

---

## 怎么用

### 给 AI 用（推荐场景）

在 Claude Code 里贴出小红书或抖音链接，加任意一种触发表达：

```
帮我看下这个：https://www.xiaohongshu.com/explore/xxxxx?xsec_token=xxx
抓一下这个抖音：https://v.douyin.com/xxxx/
解析这个小红书：https://xhslink.com/xxxx
这个素材：https://www.xiaohongshu.com/explore/xxxxx
```

Claude 会自动：
1. 校验 host 在白名单
2. 调 `scripts/fetch.sh` 抓取
3. 读取生成的 md 文件
4. 续上你的创作流程

### 手动用

```bash
./scripts/fetch.sh "https://www.xiaohongshu.com/explore/xxxxx"
```

成功时 **stdout 最后一行就是生成的 md 路径**：

```
/your/cwd/.cache/getnote/1909720929652774488.md
```

---

## 域名白名单

**只有**以下 host 会被处理，其他链接（GitHub、知乎、B 站、普通网页等）skill 会主动放弃，让 AI 改用 WebFetch / markitdown：

| 平台 | 支持的 host |
|------|-------------|
| 小红书 | `xiaohongshu.com`、`*.xiaohongshu.com`、`xhslink.com`、`*.xhslink.com` |
| 抖音 | `douyin.com`、`*.douyin.com`（含 `v.douyin.com`）、`iesdouyin.com`、`*.iesdouyin.com` |

---

## 输出格式

每条链接生成一个 markdown 文件，结构：

```markdown
---
title: "AI 生成的结构化标题"
source_title: "原网页标题"
source_url: "原始链接"
platform: "xiaohongshu" | "douyin"
note_id: "Get笔记内部 id"
note_type: "link"
created_at: "..."
updated_at: "..."
fetched_at: "本地抓取时间"
excerpt: "摘要（可能为空）"
tags: ["标签1", "标签2"]
---

# 标题

## AI 解读

<Get笔记 AI 生成的结构化精华，含表格、要点等>

## 原文

<抓取到的原始网页正文 / 视频口播转写>
```

frontmatter 里的字段可以被后续工具当索引读出（例如批量找"所有来自小红书的素材"）。

---

## 缓存机制

- 缓存目录：`<当前工作目录>/.cache/getnote/`
- 文件名：`<note_id>.md`
- **URL 索引去重**：`_index.json` 记录 `URL(去掉 query) → note_id` 的映射。同一个分享链接的 `xsec_token` 变了也不会重复抓 —— 这一点很重要，因为 Get笔记服务端不按 URL 去重，每次 `save` 都会建新笔记。
- 建议把 `.cache/` 加到项目的 `.gitignore`。

---

## 错误码

| 退出码 | 含义 | 处理 |
|--------|------|------|
| 0 | 成功（含 cache 命中） | stdout 最后一行是 md 路径 |
| 1 | 用法错误（缺 URL） | 检查调用 |
| 2 | 域名不在白名单 | 改用 WebFetch / markitdown |
| 3 | 未登录 / 依赖缺失 | 跑 `getnote auth login` 或装 `jq` |
| 4 | `getnote save` 调用失败 | 手动跑 `getnote save "<URL>"` 查具体原因 |
| 5 | 返回 JSON 解析失败 | 可能 Get笔记 API 协议变了，开 issue |

---

## 实测验证过的场景

- ✅ 小红书图文笔记 → 拿到 AI 解读 + 原文 + 图片链接
- ✅ 小红书视频笔记 → 拿到 AI 解读 + **完整口播字幕转写**
- ✅ 同链接二次抓取 → URL 索引命中，不重复调服务
- ✅ `xsec_token` 变化的同 URL → 仍命中（按 `scheme://host/path` 索引）
- ✅ 非白名单链接（GitHub 等） → 主动拒绝，提示改用 WebFetch

---

## License

[MIT](./LICENSE)

---

## 相关项目

- [Get笔记 CLI](https://github.com/iswalle/getnote-cli) —— 本 skill 的底层依赖
- [Get笔记官网](https://biji.com)
