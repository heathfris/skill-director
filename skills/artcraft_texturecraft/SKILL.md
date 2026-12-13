---
name: artcraft_texturecraft
description: >-
  使用 ArtCraft 纯 Rust 3D PBR 材质贴图绘制与烘焙引擎 TextureCraft（v0.3.2，Substance Painter 替代品）：支持读取 .tcraft 工程与常见 3D 网格（.glb/.gltf/.fbx/.dae/.usd/.abc/.obj/.ply/.stl）的材质集与 UV 报告（info）、新建贴图工程并套用智能材质（new）、烘焙法线/AO/曲率等网格贴图（bake）、按预设导出 PBR 贴图通道（export）、将 3D/2D 视口渲染为 PNG（含 GPU/CPU 路径追踪，render）、批量执行图层脚本（batch），以及 MCP 驱动。当用户说「用 texturecraft」「烘焙 3D 贴图」「导出 PBR 材质贴图」「给 3D 模型上材质」「渲染 3D 材质预览图」「检查模型 UV 报告」时使用。
---

# artcraft_texturecraft

ArtCraft 纯 Rust 3D 模型 PBR 材质贴图绘制与烘焙套件（上游：[storytold/texturecraft](https://github.com/storytold/texturecraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\texturecraft`
- **推荐 CLI 入口**：`D:\project_github\texturecraft\TextureCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\texturecraft\.local\runtime\texturecraft-0.3.2-windows-x64-portable\texturecraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\texturecraft\Start-TextureCraft.cmd`
- **MCP 服务**：`TextureCraft-CLI.cmd mcp --read-root <dir> --write-root <dir>`（或 `--bridge <port>` 桥接 `texturecraft --control <port>`；若当前会话已接入 `texturecraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$tc = "D:\project_github\texturecraft\TextureCraft-CLI.cmd"

# 1. 检查 3D 网格或 .tcraft 工程的材质集、图层、三角面数与 UV 报告（JSON）
& $tc info model.glb
& $tc info builtin:material_ball

# 2. 新建贴图工程（--sample 自动烘焙并应用智能材质）
& $tc new model.glb project.tcraft --resolution 2048 --sample

# 3. 烘焙网格贴图（Mesh Maps）
& $tc bake project.tcraft -o project_baked.tcraft --resolution 2048

# 4. 导出 PBR 贴图通道（默认：Document channels + Normal + AO）
& $tc export project_baked.tcraft .\exported_maps --format png --size 2048

# 5. 渲染 3D/2D 视口预览图（支持 --samples 路径追踪与 --cpu 软渲染）
& $tc render project_baked.tcraft preview.png --size 1280x720 --view 3d --samples 32

# 6. 查询可用引擎命令并执行单条或批量 JSON 脚本
& $tc commands
& $tc run project.tcraft <command-id> '{"key":"value"}' -o out.tcraft
& $tc batch steps.json
```

## 支持的输入格式

- 工程与网格：`.tcraft`、`.glb`、`.gltf`、`.fbx`、`.dae`、`.usd` / `.usda` / `.usdc` / `.usdz`、`.abc`、`.obj`、`.ply`、`.stl`
- 内置测试模型：`builtin:material_ball`、`sphere`、`cube`、`rounded_cube`、`cylinder`、`torus`、`plane`、`crate`、`udim_plane`
