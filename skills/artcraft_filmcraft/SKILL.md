---
name: artcraft_filmcraft
description: >-
  使用 ArtCraft 纯 Rust 专业非线性视频剪辑、调色与音频后期引擎 FilmCraft（v0.17.1，Premiere/DaVinci 替代品，专攻多段实拍/素材剪辑拼接、调色与成片导出）：支持媒体文件深度探测（probe）、检查剪辑工程与时间线序列（inspect）、通过命令或 JSONL 脚本无头执行剪辑/切分/建箱/调色（exec/run）、渲染任意时间点单帧为 PNG 预览（render）、导出成片（H.264/HEVC/ProRes/DNxHR/GIF/PNG/WAV/AAC）及 MCP 驱动。当用户说「用 filmcraft」「剪辑视频」「拼接/切分素材」「探测视频媒体信息」「渲染时间线某秒画面」时使用。做片头特效/AE 合成/表达式用 artcraft_effectcraft；画 2D 矢量动画与透明动图用 artcraft_anicraft。
---

# artcraft_filmcraft

ArtCraft 纯 Rust 专业非线性视频剪辑、调色与音频后期套件（上游：[storytold/filmcraft](https://github.com/storytold/filmcraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\filmcraft`
- **推荐 CLI 入口**（自动传入 `--data-dir .local\data`）：`D:\project_github\filmcraft\FilmCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\filmcraft\.local\runtime\filmcraft-0.17.1-windows-x64-portable\filmcraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\filmcraft\Start-FilmCraft.cmd`
- **MCP 服务**：`FilmCraft-CLI.cmd mcp`（支持 `--bridge 127.0.0.1:PORT` 控制已打开的 `filmcraft --control PORT`；若当前会话已接入 `filmcraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$fc = "D:\project_github\filmcraft\FilmCraft-CLI.cmd"

# 1. 探测视频/音频/图片序列元数据（JSON）
& $fc probe clip.mp4

# 2. 查看工程结构与当前序列，或用内置 Demo 试跑
& $fc --project edit.fcproj inspect
& $fc --demo inspect sequence

# 3. 检索可用剪辑命令与参数定义
& $fc commands --json
& $fc describe timeline.razor

# 4. 无头执行单条或批量 JSONL 剪辑脚本并保存
& $fc --project edit.fcproj --save exec timeline.razor seconds=3.5
& $fc --project edit.fcproj --save run edits.jsonl

# 5. 渲染指定秒数的单帧 PNG（快速视觉验收剪辑与调色效果）
& $fc --project edit.fcproj render --seconds 12.5 --out preview.png --scale 0.5

# 6. 查看导出预设并导出成片（h264/hevc/prores/dnxhr/gif/png/wav/aac 等）
& $fc export --list-presets
& $fc --project edit.fcproj export final.mp4 --format h264 --quality 85
& $fc --project edit.fcproj export clip.gif --start 2.0 --end 6.0 --scale 0.5 --no-audio
```

## 注意事项

- 退出码 `1` 可能是命令失败，也可能是素材离线（`offlineMedia`）——若明确接受占位帧才加 `--allow-offline`。
- 复杂剪辑前先用 `commands` / `describe <id>` 确认参数字段，导出前先用 `render --seconds ...` 抽帧确认画面正常。
