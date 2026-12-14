---
name: one_rea
description: >-
  使用 REA (Reverse Engineer Anything, morluto/rea) 对原生二进制、.NET 托管程序集、Electron/JavaScript/ASAR、Android APK、固件、打包产物和 Web/浏览器目标进行深度逆向工程、反编译、静态与运行时取证分析，以及构建 Web/Linux 桌面应用的 AgentEnv 环境。当用户说「用 REA」「逆向分析」「反编译」「拆解应用/二进制/ASAR/APK/固件」「分析这个软件/网站功能怎么实现的」「版本差异对比」时使用。普通已有完整源码仓库的架构阅读不要调用 REA；若用户目标是净室分析并驱动 Agent 从零复刻整套应用，优先用 artcraft_craft-anything。Reverse engineer native, managed, Electron/JavaScript, packaged, firmware, and browser targets with REA.
metadata:
  mode: wrapper
  upstream: "morluto/rea@main:.agents/skills/reverse-engineer-anything"
---

# one_rea

本 Skill 为 **艺名代理壳（Wrapper）**，上游原版文件保持零修改以便无冲突追踪更新。

## 本机运行时与调用方式（Windows）

- **本地安装目录**：`D:\project_github\rea`（`rea-agents@7.1.0`）
- **专用 Node.js 运行时**：`F:\Backend\nodejs\node-v24.24.0-win-x64\node.exe`（`rea-agents` 强校验 Node `^22.23.4 || ^24.22.1 || >=26.12.1`；不要用默认 `npx` 如果 PATH 仍指向 Node `24.16.0`）
- **CLI 入口（已在 PATH）**：`rea` / `rea-agents`（`C:\Users\15269\.local\bin\rea.cmd`）
- **Antigravity MCP 配置**：`C:\Users\15269\.gemini\config\mcp_config.json`（`mcpServers.rea`，285 个工具）
- **优先方式**：若当前会话已挂载 `rea` MCP 工具则直接调用；否则直接调用 CLI：
  ```powershell
  rea --version
  rea doctor --json
  rea inspect-artifact C:\path\to\target --json
  rea analyze-javascript-application C:\path\to\app --detail complete --json > app-evidence.json
  rea inspect-binary-hardening C:\path\to\program.exe --json
  ```
- **更新本地引擎**：
  ```powershell
  $env:Path = "F:\Backend\nodejs\node-v24.24.0-win-x64;$env:Path"
  Set-Location D:\project_github\rea
  npm install --no-audit --no-fund rea-agents@latest
  ```

## 执行指令

<!-- UPSTREAM_ENTRY_START rel="upstream/morluto__rea/reverse-engineer-anything/SKILL.md" -->
激活本 Skill 后，请立即读取并严格执行上游原版说明书：
- **原版入口**：`D:\project_vibecoding\121326_skill-director\upstream\morluto__rea\reverse-engineer-anything\SKILL.md`
- **原版目录**：`D:\project_vibecoding\121326_skill-director\upstream\morluto__rea\reverse-engineer-anything`
<!-- UPSTREAM_ENTRY_END -->

> 原版文档中所有相对路径（如 `references/...`、`scripts/...`、`assets/...`）均以上述**原版目录**为基准解析；若原版提及自身或同仓库其它 skill 的旧名，以本机已安装的系列名（`one_*` / `kkkk_*`）为准。