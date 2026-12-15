---
name: artcraft_soundcraft
description: >-
  使用 ArtCraft 纯 Rust 数字音频工作站 DAW 引擎 SoundCraft 处理音频与多轨工程：支持读取音频文件格式与 .scraft 工程摘要（info）、音频格式转换/重采样/位深调整/响度归一化（convert）、列出内置音频插件（plugins）、通过命令行或脚本无头驱动多轨剪辑/MIDI/混音（run/script）、控制运行中的应用（app），以及通过 MCP 驱动。当用户说「用 soundcraft」「音频重采样/归一化/改位深」「查看音频或 .scraft 工程信息」「多轨混音批处理」「DAW 命令行处理音频」时使用。涉及视频音轨提取或视频剪辑后期请用 artcraft_filmcraft。
---

# artcraft_soundcraft

- **优先 MCP**：若当前会话已连接 `soundcraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\soundcraft\SoundCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\soundcraft\Start-SoundCraft.cmd`）。
- **质量与避坑**：音频处理后必须用 `info <out>` 核对采样率、声道数、时长与位深。
