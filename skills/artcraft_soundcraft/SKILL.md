---
name: artcraft_soundcraft
description: >-
  使用 ArtCraft 纯 Rust 数字音频工作站 DAW 引擎 SoundCraft（v0.17.1）处理音频与多轨工程：支持读取音频文件格式与 .scraft 工程摘要（info）、音频格式转换/重采样/位深调整/响度归一化（convert）、列出内置音频插件（plugins）、通过命令行或脚本无头驱动多轨剪辑/MIDI/混音（run/script）、控制运行中的应用（app），以及通过 MCP 驱动。当用户说「用 soundcraft」「音频重采样/归一化/改位深」「查看音频或 .scraft 工程信息」「多轨混音批处理」「DAW 命令行处理音频」时使用。
---

# artcraft_soundcraft

ArtCraft 纯 Rust 数字音频工作站（DAW），支持多轨录音、剪辑、MIDI 与混音（上游：[storytold/soundcraft](https://github.com/storytold/soundcraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\soundcraft`
- **推荐 CLI 入口**（自动配置 `SOUNDCRAFT_CONFIG_DIR`）：`D:\project_github\soundcraft\SoundCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\soundcraft\.local\runtime\soundcraft-0.17.1-windows-x64-portable\soundcraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\soundcraft\Start-SoundCraft.cmd`
- **MCP 服务**：`SoundCraft-CLI.cmd mcp`（若当前会话已接入 `soundcraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$sc = "D:\project_github\soundcraft\SoundCraft-CLI.cmd"

# 1. 查看音频文件格式或 .scraft 工程摘要（JSON）
& $sc info audio.wav
& $sc info project.scraft

# 2. 音频转换：重采样、修改位深、响度归一化（具体参数先看 convert --help）
& $sc convert --help
& $sc convert input.wav output.wav

# 3. 查询所有内置音频效果插件与引擎命令详情
& $sc plugins
& $sc commands
& $sc describe <command-id>

# 4. 在新建 / Demo / 已有工程上执行引擎命令或批处理脚本（每行 `ID JSON`）
& $sc run --help
& $sc script mix_steps.txt

# 5. 桥接控制正在运行的 SoundCraft 桌面端
& $sc app --help
```

## 工作流建议

- 执行 `convert`、`run`、`script` 前先用 `<subcommand> --help` 和 `commands` / `describe <id>` 查看精确参数，确保采样率、位深与输出路径符合要求。
- 处理完成后用 `info <out>` 核对采样率、声道数、时长与位深。
