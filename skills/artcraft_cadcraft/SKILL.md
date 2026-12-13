---
name: artcraft_cadcraft
description: >-
  使用 ArtCraft 纯 Rust 现代 2D/3D CAD 制图与建模引擎 CADCraft（v0.16.0，AutoCAD 替代品）：支持解析 DXF/DWG/DWT 图纸摘要信息（info）、将图纸无头转换为 DXF/DWG/DWT/SVG/PNG/PDF（convert）、通过命令行脚本自动打开/新建并绘制修改工程图（run）、生成内置示例图纸（sample）、查询全部 CAD 命令目录（commands），以及通过 MCP 驱动。当用户说「用 cadcraft」「转换 DWG/DXF 到 PDF/SVG/PNG」「查看 CAD 图纸信息」「用脚本画 2D/3D CAD 图」「批量处理工程图纸」时使用。
---

# artcraft_cadcraft

ArtCraft 纯 Rust 现代 2D / 3D CAD 制图与建模套件。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\cadcraft`
- **CLI 二进制**：`D:\project_github\cadcraft\cadcraft-cli.exe`
- **桌面 GUI**：`D:\project_github\cadcraft\cadcraft.exe`
- **MCP 服务**：`D:\project_github\cadcraft\cadcraft-cli.exe mcp`（无头绘图会话或桥接运行中的应用；若当前会话已接入 `cadcraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$cad = "D:\project_github\cadcraft\cadcraft-cli.exe"

# 1. 查看 CAD 图纸摘要信息（JSON）
& $cad info drawing.dxf

# 2. 图纸格式转换（按输出后缀自动识别：dxf / dwg / dwt / svg / png / pdf）
& $cad convert drawing.dwg drawing.pdf
& $cad convert drawing.dxf preview.png
& $cad convert drawing.dxf drawing.svg

# 3. 查询完整 CAD 绘图命令目录（JSON）
& $cad commands

# 4. 打开已有图纸或新建图纸，按脚本顺序执行绘图/修改并导出
& $cad run --help

# 5. 生成内置示例图纸（便于测试流程）
& $cad sample --help
```

## 工作流建议

- 自动绘图或改图前，先用 `commands` 获取准确命令名与参数，再用 `convert ... preview.png` 或 `svg` 渲染出图做视觉检查，确保尺寸、图层与标注无误。
