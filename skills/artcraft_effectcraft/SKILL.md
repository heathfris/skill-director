---
name: artcraft_effectcraft
description: >-
  使用 ArtCraft 纯 Rust 动态图形与视觉特效合成引擎 EffectCraft（v0.26.0，After Effects 替代品，专攻片头动效、多图层特效合成、表达式与 3D 摄像机）：支持关键帧动画、308 种内置特效、图层样式、表达式、读取/修改属性（props/get/set）、运行 After Effects 风格 .jsx 脚本（script）、基于模板渲染（--template）、导出单帧 PNG 或 H.264/HEVC/AV1/ProRes/WebM/EXR/GIF 成片及 MCP 驱动。当用户说「用 effectcraft」「做片头动效/特效合成」「After Effects 替代」「跑 jsx 动效脚本」「渲染动效模板」时使用。常规多段视频剪辑拼接用 artcraft_filmcraft；2D 矢量逐帧动画与透明动图用 artcraft_anicraft。
---

# artcraft_effectcraft

- **优先 MCP**：若当前会话已连接 `effectcraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\effectcraft\EffectCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\effectcraft\Start-EffectCraft.cmd`）。
- **质量与避坑**：
- 支持 AE 风格 `.jsx` 脚本与表达式；全片 `render` 前必须先用 `render-frame` 抽关键帧 PNG 验收。