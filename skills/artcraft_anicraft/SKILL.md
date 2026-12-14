---
name: artcraft_anicraft
description: >-
  使用 ArtCraft 纯 Rust 2D 矢量动画与逐帧动画引擎 AniCraft（v0.3.0，Adobe Animate / Flash 替代品，专攻 2D 矢量逐帧动画、解析 .fla 与透明动图）：支持新建与编辑 2D 动画文档（new/exec/run）、查看文档状态（info）、解析传统 Flash 8-CS4 .fla 文件结构（fla-dump）、渲染单帧或帧序列 PNG（render/render-seq）、直接导出无损透明动图 GIF/APNG/WebP 及 MCP 驱动。当用户说「用 anicraft」「做 2D 矢量动画」「导出透明 APNG/WebP/GIF 动图」「解析 fla 文件」时使用。多段视频剪辑用 artcraft_filmcraft；特效合成与 AE 表达式用 artcraft_effectcraft。
---

# artcraft_anicraft

ArtCraft 纯 Rust 开源 2D 矢量动画编辑器（上游：[storytold/anicraft](https://github.com/storytold/anicraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\anicraft`
- **推荐 CLI 入口**：`D:\project_github\anicraft\AniCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\anicraft\.local\runtime\anicraft-0.3.0-windows-x64-portable\anicraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\anicraft\Start-AniCraft.cmd`
- **MCP 服务**：`AniCraft-CLI.cmd mcp`（stdio MCP 服务；若当前会话已接入 `anicraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$ac = "D:\project_github\anicraft\AniCraft-CLI.cmd"

# 1. 新建空白动画文档、查看文档状态与解析旧版 Flash .fla 文件
& $ac new anim.anicraft
& $ac info anim.anicraft
& $ac fla-dump legacy.fla

# 2. 查询可用命令与全部导出格式（含插件）
& $ac commands
& $ac formats

# 3. 执行单条命令或批量 JSON 动画脚本（[{cmd, params}, ...]）
& $ac exec --help
& $ac run --help

# 4. 渲染单帧 PNG 或指定帧范围 PNG 序列（注意命令行 --frame/--from/--to 为 1-based）
& $ac render anim.anicraft --frame 1 --out frame1.png
& $ac render-seq anim.anicraft --from 1 --to 24 --out .\frames

# 5. 导出动图（GIF / 全彩透明 APNG / 无损透明 WebP）或通用格式
& $ac gif anim.anicraft out.gif
& $ac apng anim.anicraft out.png
& $ac webp anim.anicraft out.webp
& $ac export --help
```

## 注意事项

- **帧号基准差异**：命令行参数（`--frame`、`--from`、`--to`）是 **1-based**（从第 1 帧开始，和时间轴一致）；而 JSON 命令参数与脚本内部的帧号是 **0-based**（从 0 开始），写脚本时注意换算。
- 导出动图前建议先用 `render` 抽帧确认透明通道与构图无误。
