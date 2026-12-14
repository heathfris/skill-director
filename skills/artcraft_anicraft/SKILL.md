---
name: artcraft_anicraft
description: >-
  使用 ArtCraft 纯 Rust 2D 矢量动画与逐帧动画引擎 AniCraft（v0.3.0，Adobe Animate / Flash 替代品，专攻 2D 矢量逐帧动画、解析 .fla 与透明动图）：支持新建与编辑 2D 动画文档（new/exec/run）、查看文档状态（info）、解析传统 Flash 8-CS4 .fla 文件结构（fla-dump）、渲染单帧或帧序列 PNG（render/render-seq）、直接导出无损透明动图 GIF/APNG/WebP 及 MCP 驱动。当用户说「用 anicraft」「做 2D 矢量动画」「导出透明 APNG/WebP/GIF 动图」「解析 fla 文件」时使用。多段视频剪辑用 artcraft_filmcraft；特效合成与 AE 表达式用 artcraft_effectcraft。
---

# artcraft_anicraft

- **优先 MCP**：若当前会话已连接 `anicraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\anicraft\AniCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\anicraft\Start-AniCraft.cmd`）。
- **质量与避坑**：
- **易错点**：命令行 `--frame`/`--from`/`--to` 为 **1-based**，而 JSON 脚本参数内部帧号为 **0-based**；导出动图前先 `render` 抽帧确认透明通道。