---
name: artcraft_filmcraft
description: >-
  使用 ArtCraft 纯 Rust 专业非线性视频剪辑、调色与音频后期引擎 FilmCraft（v0.17.1，Premiere/DaVinci 替代品，专攻多段实拍/素材剪辑拼接、调色与成片导出）：支持媒体文件深度探测（probe）、检查剪辑工程与时间线序列（inspect）、通过命令或 JSONL 脚本无头执行剪辑/切分/建箱/调色（exec/run）、渲染任意时间点单帧为 PNG 预览（render）、导出成片（H.264/HEVC/ProRes/DNxHR/GIF/PNG/WAV/AAC）及 MCP 驱动。当用户说「用 filmcraft」「剪辑视频」「拼接/切分素材」「探测视频媒体信息」「渲染时间线某秒画面」时使用。做片头特效/AE 合成/表达式用 artcraft_effectcraft；画 2D 矢量动画与透明动图用 artcraft_anicraft。
---

# artcraft_filmcraft

- **优先 MCP**：若当前会话已连接 `filmcraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\filmcraft\FilmCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\filmcraft\Start-FilmCraft.cmd`）。
- **质量与避坑**：
- 导出前先用 `render --seconds S --out preview.png` 抽帧确认画面；退出码 `1` 可能是离线素材（`offlineMedia`），仅明确接受占位帧时才加 `--allow-offline`。