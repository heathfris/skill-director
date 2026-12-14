---
name: artcraft_cadcraft
description: >-
  使用 ArtCraft 纯 Rust 现代 2D/3D CAD 制图与建模引擎 CADCraft（v0.16.0，AutoCAD 替代品）：支持解析 DXF/DWG/DWT 图纸摘要信息（info）、将图纸无头转换为 DXF/DWG/DWT/SVG/PNG/PDF（convert）、通过命令行脚本自动打开/新建并绘制修改工程图（run）、生成内置示例图纸（sample）、查询全部 CAD 命令目录（commands），以及通过 MCP 驱动。当用户说「用 cadcraft」「转换 DWG/DXF 到 PDF/SVG/PNG」「查看 CAD 图纸信息」「用脚本画 2D/3D CAD 图」「批量处理工程图纸」时使用。
---

# artcraft_cadcraft

- **优先 MCP**：若当前会话已连接 `cadcraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\cadcraft\cadcraft-cli.exe`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\cadcraft\cadcraft.exe`）。
- **质量与避坑**：
- 自动绘图或改图后必须 `convert` 为 PNG/SVG 检查尺寸、图层与标注无错位。