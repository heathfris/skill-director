---
name: one_game-anything
description: >-
  使用 HKUDS/Game-Anything 框架把任意领域的真实知识与规则做成可玩的原创互动浏览器游戏（玩中学、寓教于乐），支持风格审批、灰盒试玩、可玩反馈迭代、自动视觉/规则验证、AI Agent 训练环境导出，以及为已有游戏（Minecraft、Civilization、Cities: Skylines、Stardew Valley、Terraria、GTA V）制作真实规则 Mod。当用户说「用 Game-Anything 做游戏」「把这个知识点做成游戏」「做个互动学习游戏」「play games learn anything」「给我的游戏做个知识 Mod」或恢复已有项目的试玩与评审时使用。不用于纯选择题测验或静态课件。
metadata:
  mode: wrapper
  upstream: "HKUDS/Game-Anything@main:harness/skills/game-anything"
---

# one - 知识做成游戏 (Game-Anything) (`one_game-anything`)

本 Skill 为 **艺名代理壳（Wrapper）**，上游原版文件保持零修改以便无冲突追踪更新。

## 本机环境与仓库配置（Local Setup）

- **本地完整仓库**：`D:\project_github\Game-Anything`
- **本地 Node.js**：`F:\Backend\nodejs\node-v24.16.0-win-x64`（或 `node-v24.24.0-win-x64`）
- **CLI 入口**：`node D:\project_github\Game-Anything\harness\cli\ga.mjs <command>`
- **全部 36 个上游子技能**：`D:\project_github\Game-Anything\harness\skills\`
- **Harness 工作流文档**：`D:\project_github\Game-Anything\harness\README.md`
- 首次使用或缺少浏览器时：在 `D:\project_github\Game-Anything` 执行 `npm install` 和 `npx --no-install playwright install chromium`，并通过 `node harness\cli\ga.mjs doctor` 验证。

## 执行指令

<!-- UPSTREAM_ENTRY_START rel="upstream/HKUDS__Game-Anything/game-anything/SKILL.md" -->
激活本 Skill 后，请立即读取并严格执行上游原版说明书：
- **原版入口**：`D:\project_vibecoding\121326_skill-director\upstream\HKUDS__Game-Anything\game-anything\SKILL.md`
- **原版目录**：`D:\project_vibecoding\121326_skill-director\upstream\HKUDS__Game-Anything\game-anything`
<!-- UPSTREAM_ENTRY_END -->

> 原版文档中所有相对路径（如 `references/...`、`scripts/...`、`assets/...`）均以上述**原版目录**为基准解析；若原版提及自身或同仓库其它 skill 的旧名，以本机已安装的系列名（`one_*` / `kkkk_*`）为准。