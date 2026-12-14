---
name: artcraft_deckcraft
description: >-
  使用 ArtCraft 纯 Rust 现代演示文稿与幻灯片引擎 DeckCraft（v0.20.0，PowerPoint / Keynote 替代品）：支持读写 .deckcraft 与 .pptx 文件、查看幻灯片/版式/主题元数据（info）、通过无头命令批量创建与修改幻灯片并保存（run）、将幻灯片页面及切换转场动画帧渲染为 PNG 预览（render / render-transition）、按扩展名转换导出格式（convert，如 PDF/PPTX），以及通过 MCP 或 --control 桥接实时应用。当用户说「用 deckcraft」「做 PPT / 演示文稿」「读取/转换 pptx」「把 PPT 渲染成 PNG 图片检查排版」「批量生成幻灯片」时使用。
---

# artcraft_deckcraft

- **优先 MCP**：若当前会话已连接 `deckcraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\deckcraft\DeckCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\deckcraft\Start-DeckCraft.cmd`）。
- **质量与避坑**：
- 生成或修改 `.pptx`/`.deckcraft` 后必须用 `render` 导出每页 PNG 检查文字溢出与遮挡再交付。