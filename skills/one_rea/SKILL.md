---
name: one_rea
description: >-
  使用 REA (Reverse Engineer Anything, morluto/rea) 对原生二进制、.NET 托管程序集、Electron/JavaScript/ASAR、Android APK、固件、打包产物和 Web/浏览器目标进行深度逆向工程、反编译、静态与运行时取证分析，以及构建 Web/Linux 桌面应用的 AgentEnv 环境。当用户说「用 REA」「逆向分析」「反编译」「拆解应用/二进制/ASAR/APK/固件」「分析这个软件/网站功能怎么实现的」「版本差异对比」时使用。普通已有完整源码仓库的架构阅读不要调用 REA；若仅需分析应用/网站实现并输出取证或调查报告（不复刻）请用本 skill，若目标是驱动 Agent 从零净室复刻整套应用则优先用 artcraft_craft-anything。
metadata:
  mode: wrapper
  upstream: "morluto/rea@main:.agents/skills/reverse-engineer-anything"
---

# one_rea

<!-- UPSTREAM_ENTRY_START rel="upstream/morluto__rea/reverse-engineer-anything/SKILL.md" -->
激活本 Skill 后，请立即读取并严格执行上游原版说明书：
- **原版入口**：`D:\project_vibecoding\121326_skill-director\upstream\morluto__rea\reverse-engineer-anything\SKILL.md`
- **原版目录**：`D:\project_vibecoding\121326_skill-director\upstream\morluto__rea\reverse-engineer-anything`
<!-- UPSTREAM_ENTRY_END -->

> 保持纯净指针：优先使用当前会话已连接的 `rea` MCP 默认工具与 Schema；无 MCP 时再使用 PATH 中的 `rea` CLI（引擎位于 `D:\project_github\rea`）。原版文档内的相对路径（如 `references/...`）均以「原版目录」为准解析。
