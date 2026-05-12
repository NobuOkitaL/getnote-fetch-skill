---
name: getnote-fetch
description: 把小红书和抖音的链接（xiaohongshu.com / xhslink.com / douyin.com / v.douyin.com / iesdouyin.com）通过 getnote CLI 抓成本地 md 素材，存到 `<cwd>/.cache/getnote/<note_id>.md`，供后续内容创作流程读取。当用户在对话里贴出这两个站点的链接，或说「抓一下这个链接」「这个小红书笔记」「这个抖音视频」「参考这个素材」「解析这个链接」「把这个存下来」等触发意图时，必须使用此 skill，不要用 WebFetch（小红书/抖音反爬，WebFetch 拿不到正文）。**仅限上述域名**——github、技术博客、知乎、b 站等其他链接走 WebFetch 或 markitdown，不要走此 skill。
---

# getnote-fetch

把小红书 / 抖音链接通过 `getnote save` 自动抓成本地 md 素材，便于在创作流程里直接消费。

`getnote save` 是异步任务，CLI 在 `-o json` 模式下会自动轮询直到笔记内容就绪，所以一次调用就能拿到包含 `web_content`（抓取到的原始网页正文）的完整 JSON。

## 触发判断

URL 的 host 必须命中以下白名单，才用此 skill：

- 小红书：`xiaohongshu.com`、`*.xiaohongshu.com`、`xhslink.com`、`*.xhslink.com`
- 抖音：`douyin.com`、`*.douyin.com`（含 `v.douyin.com` 短链）、`iesdouyin.com`、`*.iesdouyin.com`

其他链接全部不要走此 skill：

| 链接类型 | 改用 |
|---------|------|
| GitHub、技术博客、新闻、知乎、B 站 等普通网页 | `WebFetch` |
| YouTube 视频 | `markitdown`（拿字幕） |
| PDF / DOCX / PPTX 等本地文档 | `markitdown` |
| 用户只提到"小红书/抖音"但没给链接 | 没东西可抓，正常对话即可 |

判断时只看 URL 的 host，不要看用户的意图描述——意图再像"抓素材"，host 不在白名单也不能用。

## Quick start

```bash
~/.claude/skills/getnote-fetch/scripts/fetch.sh "<URL>"
```

成功时 **stdout 最后一行 = md 文件的绝对路径**，直接用 `Read` 读那个路径。

## Workflow

1. **校验 URL host** —— 不在白名单就明确告诉用户走 WebFetch / markitdown，本 skill 不接管。
2. **跑脚本**：`~/.claude/skills/getnote-fetch/scripts/fetch.sh "<URL>"`。脚本会自己处理 cache 目录创建、轮询、字段提取、md 落盘。
3. **读取 md** —— 用 `Read` 读 stdout 最后一行的路径，把内容用于后续创作（content-studio、material-fusion、ip-writer 等）。
4. **cache 命中场景**：脚本若在 stderr 输出 `Already cached (by URL)`，说明这个链接之前抓过，stdout 仍是同一个 md 路径，直接读即可，不会重复请求 getnote。客户端按 URL 的 `scheme://host/path` 做 cache 索引（存在 `_index.json`），自动忽略 `xsec_token` 这类会变的 query 参数。
5. **多链接**：用户一次给多个链接，逐个跑脚本即可（脚本没设计成批量入参，保持单一职责）。

## Md 文件结构

脚本写出的 md 长这样：

```markdown
---
title: "笔记标题"
source_url: "原始链接"
note_id: "Get 笔记内部 id"
type: "link"
source: "xiaohongshu"
created_at: "ISO8601"
updated_at: "ISO8601"
fetched_at: "本地抓取时间"
excerpt: "摘要"
tags: []
---

# 笔记标题

<正文：优先 web_content（抓取到的原始网页内容），fallback 到 content>
```

frontmatter 里的字段，后续工具可以当索引读出来（例如批量找"所有来自小红书的素材"）。

## 错误处理

| 退出码 | 含义 | 给用户的回复 |
|--------|------|------|
| 0 | 成功（包括 cache 命中） | 报告 md 路径，开始读取 |
| 1 | 用法错误（缺 URL 参数） | 不应该发生；说明 skill 被错误调用 |
| 2 | 域名不在白名单 | 告诉用户此链接不是小红书/抖音，建议改用 WebFetch |
| 3 | 未登录 / 依赖缺失 | 指引用户执行 `! getnote auth login`（注意要带 `!`，浏览器 OAuth） |
| 4 | `getnote save` 调用失败 | 把 stderr 透传给用户，建议手动跑 `getnote save "<URL>"` 看具体报错（链接是否失效、网络是否正常） |
| 5 | 返回 JSON 解析失败 | 大概率是 getnote API 协议变了，把原始 JSON 告知用户排查 |

不要做花式重试。短暂网络抖动让用户手动再来一次即可，多次重试只会把问题藏起来。

## Cache 和 gitignore

Cache 写到 `<cwd>/.cache/getnote/`，跟当前工作目录绑定。同一个商单/项目下抓的素材就近放，跨项目互不污染。

如果当前目录在 git repo 里，提醒用户检查 `.cache/` 是否被 gitignore：

```bash
git check-ignore -q .cache/ && echo "ignored ✓" || echo "NOT ignored — 提示用户"
```

不要自动改 `.gitignore`，只做提示。

## 边界

- 此 skill **只负责"链接 → 本地 md"**这一步。后续怎么用（融入提纲、做参考、对比分析），交给 content-studio / material-fusion / ip-writer 等创作 skill 处理。
- 不做 getnote 知识库管理（kbs / tag / search）。如果用户想把抓到的素材塞进某个知识库，让他们直接跑 `getnote kb add <topic_id> <note_id>`，那是另一回事。
- 不抓取链接以外的输入（纯文字、图片）—— `getnote save` 也支持这两种，但本 skill 的定位是"省掉手动复制粘贴小红书/抖音的体力活"，不扩散。
