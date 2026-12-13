---
name: one_skill-director
description: >-
  Skill 统一总管（原 one_update 升级版）：以「Git 总仓 + 艺名壳（Wrapper）+ 原版隔离（Upstream）+ 多 Agent 自动同步」架构管理所有自建与 GitHub 外部整合 skill。支持系列化命名规范校验（<series>_<kebab-case>）、新 skill 入库建壳、改艺名（-Rename）、下架（-Remove）、上游检查与无冲突更新、Git 版本历史/Diff 查看、一键回退（-Rollback）、自动生成总仓 README.md，以及一键同步到 Antigravity / Codex / Alma。
  当用户说「更新 skill」「检查 skill 更新」「回退 skill」「给 skill 改名」「删除/下架 skill」「查看 skill 历史」「同步 skill」「新建/整合 skill 入库」「整理 skill 目录」「/one_skill-director」时使用。
---

# One Skill Director — 多 Agent Skill 总管

总仓位置：`D:\project_vibecoding\121326_skill-director`（完整规范见总仓根目录 `RULES.md`）。

## 核心架构（艺名壳模式）

- **`skills/<series>_<kebab-case>/`**：同步给各 Agent 的入口。
  - **外部 Skill**：轻量艺名壳 `SKILL.md`（调用名 + 触发词 + 本机环境说明 + 指向 `upstream/` 的入口标记）+ 自动生成的 Codex 专属 `agents/openai.yaml`（纯调用名 + 精简简介）。
  - **本地 Skill**：直接写在 `skills/<series>_<kebab-case>/` + 自动生成的 `agents/openai.yaml`。
- **`upstream/<owner>__<repo>/<upstream_name>/`**：GitHub 原版文件一字不改；更新时**只替换这里**，艺名壳和本机定制永远不受影响。
- **大型工具型引擎隔离**：需要独立软件/二进制/大体积依赖的项目（如 `one_rea`、`one_game-anything`、`one_video-down`），程序本体装在 `D:\project_github\<项目名>`，并在 `sources.json` 记录 `runtime` 信息，通过 `-Doctor` 随时检查就绪状态。
- **Git 版本控制 + 一键回退**：每次更新/回退自动在总仓 `git commit`，随时可查历史、看 diff、秒级回退。

## 常用操作命令

核心脚本位于 [scripts/director.ps1](scripts/director.ps1)，清单位于 [sources.json](sources.json)。

### 1. 只读体检、检查更新与本地引擎诊断
```powershell
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -CheckOnly
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -Doctor
```
`-CheckOnly` 检查命名合规、未登记 skill 与上游更新；`-Doctor` 检查大型工具型 skill 在 `D:\project_github\` 的引擎是否就绪（换新电脑时给出安装命令）。

### 2. 更新外部 Skill（自动保壳 + 刷新 README + 同步 Agent + Git 提交，加 `-Push` 顺带推上 GitHub）
```powershell
# 更新全部有新版本的外部 skill
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -Update -Push

# 只更新单个 skill
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -Update -Skill one_rea -Push
```

### 3. 查看 Git 历史与差异
```powershell
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -History
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -History -Skill one_rea
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -Diff -Skill one_rea
```

### 4. 回退、改艺名与下架
```powershell
# 一键回退到指定 commit（默认上一版，可加 -Push）
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -Rollback -Skill one_rea -To <commit>

# 一键改艺名（自动改目录、SKILL.md name、sources.json、README、同步各 Agent 并提交）
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -Rename -Skill <old_name> -To <new_name>

# 一键下架 skill（自动清理同步目标，历史仍留在 Git 中可找回）
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -Remove -Skill <name>
```

### 5. 手动同步所有 Agent 或重生成 README
```powershell
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\sync-agents.ps1"
pwsh -NoProfile -File "D:\project_vibecoding\121326_skill-director\skills\one_skill-director\scripts\director.ps1" -GenReadme
```

## 新建 / 整合新 Skill 标准流程

1. **定系列与名称**：按 `<series>_<kebab-case>` 命名（系列与技能名间用 `_`，技能名多词用 `-`）；若用户只说了系列（如“个人”）未定名，自动起一个贴切的英文连字符名（如 `one_screen-translate`）。
2. **分类落盘**：
   - **轻量型外部 Skill** → 原版放 `upstream/<owner>__<repo>/<upstream_name>/`，在 `skills/<local_name>/` 创建艺名壳 `SKILL.md`（带 `<!-- UPSTREAM_ENTRY_START rel="..." -->` 标记）。
   - **大型工具型 Skill** → 软件/引擎本体装在 `D:\project_github\<项目名>`，说明书放 `upstream/`（若有），在艺名壳写明本机路径与安装命令，并在 `sources.json` 登记 `runtime`（`dir`/`requires`/`verify`/`install`）。
   - **纯本地自建 Skill** → 直接放 `skills/<local_name>/`。
3. **登记与闭环**：写入 `sources.json` → 运行 `director.ps1 -GenReadme`（自动同步生成 Codex `agents/openai.yaml` 与总仓 `README.md`）→ 运行 `sync-agents.ps1` → 在总仓执行 `git add -A && git commit -m "feat(<local_name>): ..."`。
4. **汇报**：告知用户新 skill 调用名、系列归属、同步到的 Agent 列表，并提醒新开会话生效。
