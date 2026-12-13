---
name: artcraft_craft-anything
description: >-
  使用 ArtCraft 开源“净室”软件分析与复刻引擎 Craft Anything（v0.4.0）：先以证据驱动方式分析任意网站、桌面应用、游戏、APK、Electron/ASAR、WASM、固件或二进制的实现机制，在持久化项目（*.cany）中维护简报/计划/假设/证据链并输出 Markdown/HTML 调查报告，再驱动编码 Agent 从零净室复刻并持续比对收敛（rebuild）。当用户说「用 craft-anything」「净室复刻一个应用/网站/游戏」「证据驱动分析这个软件怎么实现的」「用 Craft Anything 出调查报告并复刻」时使用。普通已有完整源码仓库的架构阅读直接读源码，不需调用本 skill。
---

# artcraft_craft-anything

ArtCraft 开源证据驱动分析与净室复刻引擎（上游：[storytold/craft-anything](https://github.com/storytold/craft-anything)，本地同步自官方 `crates/setup/src/skill.md`）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\craft-anything`
- **推荐 CLI 入口**（自动配置 `CRAFT_ANYTHING_CONFIG_DIR`）：`D:\project_github\craft-anything\CraftAnything-CLI.cmd`
- **CLI 二进制**：`D:\project_github\craft-anything\dist\craft-anything-0.4.0-windows-x64-portable\craft-anything-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\craft-anything\Start-CraftAnything.cmd`
- **MCP 服务**：`CraftAnything-CLI.cmd mcp`（若当前会话已接入 `craft-anything` MCP 工具可优先直调；无需每次先跑 `setup` 或 `doctor`）

## 常用 CLI 命令

```powershell
$ca = "D:\project_github\craft-anything\CraftAnything-CLI.cmd"

# 1. 环境诊断与能力列表
& $ca doctor
& $ca capabilities
& $ca commands

# 2. 对目标文件/应用做初次分诊，并将证据保存在 *.cany 工程目录中
& $ca --project .\demo.cany triage C:\path\to\target

# 3. 输出调查报告（Markdown 或 HTML）
& $ca --project .\demo.cany report
& $ca --project .\demo.cany report --html

# 4. 净室复刻（默认 --clean-room，只从外部观察行为；需深入读取内部时显式加 --deep）
& $ca --project .\demo.cany rebuild --help
```

## 证据驱动与净室工作流（遵循官方规范）

1. **工具集与净室边界**：
   - 默认只列出核心工具集，调用 `list_toolsets` / `enable_toolset` 按需开启 native / android / apple / web / runtime 等工具集。
   - 默认处于 **Clean Room（净室模式，Deep mode 关闭）**：绝不读取目标内部源码/字节码；若问题必须开启 Deep mode，先向用户说明并征得同意（加 `--deep` 或切换设置），不要自行绕过。
2. **持久化工作记忆（`*.cany`）**：
   - 启动/续做先调 `core_investigation_show` 和 `core_session_show`；
   - 新任务先写简报 `core_brief_write` 与计划 `core_plan_update`；
   - 形成可验证猜想用 `core_hypothesis_record` / `core_hypothesis_update`，已证实结论用 `core_finding_record` 并附带证据 ID（`ev_...`），每轮结束写 `core_handoff_write`。
3. **结论严谨性**：
   - 明确区分 **观察事实（Observed）**、**推导结果（Derived）** 与 **推断（Inferred）**；
   - 任何涉及运行目标代码或改动连接设备的操作须先取得用户明确确认（`consent_required` / `--allow-run`）；
   - 绝不把密钥、Cookie 或个人隐私写入笔记、结论或交接记录。
