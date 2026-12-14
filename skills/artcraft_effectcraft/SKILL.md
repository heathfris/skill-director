---
name: artcraft_effectcraft
description: >-
  使用 ArtCraft 纯 Rust 动态图形与视觉特效合成引擎 EffectCraft（v0.26.0，After Effects 替代品，专攻片头动效、多图层特效合成、表达式与 3D 摄像机）：支持关键帧动画、308 种内置特效、图层样式、表达式、读取/修改属性（props/get/set）、运行 After Effects 风格 .jsx 脚本（script）、基于模板渲染（--template）、导出单帧 PNG 或 H.264/HEVC/AV1/ProRes/WebM/EXR/GIF 成片及 MCP 驱动。当用户说「用 effectcraft」「做片头动效/特效合成」「After Effects 替代」「跑 jsx 动效脚本」「渲染动效模板」时使用。常规多段视频剪辑拼接用 artcraft_filmcraft；2D 矢量逐帧动画与透明动图用 artcraft_anicraft。
---

# artcraft_effectcraft

ArtCraft 纯 Rust 开源动态图形与视觉特效合成套件（上游：[storytold/effectcraft](https://github.com/storytold/effectcraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\effectcraft`
- **推荐 CLI 入口**：`D:\project_github\effectcraft\EffectCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\effectcraft\.local\runtime\effectcraft-0.26.0-windows-x64-portable\effectcraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\effectcraft\Start-EffectCraft.cmd`
- **MCP 服务**：`EffectCraft-CLI.cmd mcp`（支持 `--autosave` 或 `--bridge PORT` 桥接运行中的应用，以及 `--automation-read-root` / `--automation-write-root` 目录限制；若当前会话已接入 `effectcraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$ec = "D:\project_github\effectcraft\EffectCraft-CLI.cmd"

# 1. 查看工程摘要或用内置 Demo 试跑
& $ec --project comp.ecproj info --json
& $ec --demo info --json

# 2. 查询可用命令、图层属性树与读写属性值/表达式
& $ec commands --json
& $ec --project comp.ecproj props - "#1" --flat --json
& $ec --project comp.ecproj get - "#1" "transform.opacity" --time 1.0 --json
& $ec --project comp.ecproj --save set - "#1" "transform.position" "[960,540]" --time 0.5
& $ec --project comp.ecproj --save set - "#1" "transform.rotation" "0" --expression "time * 90"

# 3. 批量执行命令或运行 After Effects 风格 .jsx 脚本
& $ec --project comp.ecproj --save run --commands steps.jsonl
& $ec script animate.jsx comp.ecproj --save

# 4. 渲染单帧 PNG 预览（支持 --transparent 透明背景与 --template 模板）
& $ec --project comp.ecproj render-frame --time 1.5 --scale 0.5 --out preview.png
& $ec render-frame --template title.ectemplate --values vars.json --out title_preview.png

# 5. 导出视频 / GIF / 序列帧（h264|hevc|av1|prores|webm|png|jpeg|tiff|exr|tga|gif|wav|aiff）
& $ec --project comp.ecproj render --out final.mp4 --format h264 --resolution full --quality best
& $ec --project comp.ecproj render --out loop.gif --format gif --start 0 --end 3 --fps 24
```

## 工作流建议

- 修改合成、关键帧或表达式后，先用 `render-frame --time ... --out preview.png` 抽取关键时间点画面检查效果，再执行全片 `render`。
- 复杂批量动画建议用 `--commands steps.jsonl` 或 `script FILE.jsx` 执行，避免命令行长度限制。
