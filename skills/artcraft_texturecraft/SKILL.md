---
name: artcraft_texturecraft
description: >-
  使用 ArtCraft 纯 Rust 3D PBR 材质贴图绘制与烘焙引擎 TextureCraft（v0.3.2，Substance Painter 替代品）：支持读取 .tcraft 工程与常见 3D 网格（.glb/.gltf/.fbx/.dae/.usd/.abc/.obj/.ply/.stl）的材质集与 UV 报告（info）、新建贴图工程并套用智能材质（new）、烘焙法线/AO/曲率等网格贴图（bake）、按预设导出 PBR 贴图通道（export）、将 3D/2D 视口渲染为 PNG（含 GPU/CPU 路径追踪，render）、批量执行图层脚本（batch），以及 MCP 驱动。当用户说「用 texturecraft」「烘焙 3D 贴图」「导出 PBR 材质贴图」「给 3D 模型上材质」「渲染 3D 材质预览图」「检查模型 UV 报告」时使用。
---

# artcraft_texturecraft

- **优先 MCP**：若当前会话已连接 `texturecraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\texturecraft\TextureCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\texturecraft\Start-TextureCraft.cmd`）。
- **质量与避坑**：
- 烘焙/改材质后用 `render` 导出 3D/2D 视口 PNG 确认贴图与 UV 无穿帮。