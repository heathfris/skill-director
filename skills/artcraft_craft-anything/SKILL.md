---
name: artcraft_craft-anything
description: >-
  使用 ArtCraft 开源“净室”软件分析与复刻引擎 Craft Anything（v0.4.0）：先以证据驱动方式分析任意网站、桌面应用、游戏、APK、Electron/ASAR、WASM、固件或二进制的实现机制，在持久化项目（*.cany）中维护简报/计划/假设/证据链并输出 Markdown/HTML 调查报告，再驱动编码 Agent 从零净室复刻并持续比对收敛（rebuild）。当用户说「用 craft-anything」「净室复刻一个应用/网站/游戏」「证据驱动分析并从零复刻」时使用。若仅需深度二进制反编译或静态/运行时取证分析（不涉及净室复刻），优先用 one_rea；已有完整源码仓库直接读源码即可。
---

# artcraft_craft-anything

- **优先 MCP**：若当前会话已连接 `craft-anything` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\craft-anything\CraftAnything-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\craft-anything\Start-CraftAnything.cmd`）。
- **质量与避坑**：
- 默认处于 Clean Room（净室模式），需要深读目标源码/字节码时必须先征得用户同意再切 `--deep`；结论须区分 Observed/Derived/Inferred 并附证据 ID（`ev_...`），绝不记录密钥或隐私。