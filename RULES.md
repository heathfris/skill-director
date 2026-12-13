# 跨 Agent 通用 Skill 规范（`one_skill-director`）

本文件适用于你使用的所有 AI Agent（Antigravity、Codex、Alma 等）。

## 1. 唯一真源与目录架构

所有个人与外部整合的 Skill 统一维护在 Git 总仓 `D:\project_vibecoding\121326_skill-director`：

- **`skills/`**：实际同步给各 Agent 的技能目录（通过 `sync-agents.ps1` 同步至 Antigravity / Codex / Alma）。
  - **纯本地自建 Skill**：直接存放在 `skills/<series>_<name>/`。
  - **GitHub 外部整合 Skill**：采用**艺名壳（Wrapper）**模式，`skills/<series>_<name>/SKILL.md` 只保留调用名、触发词、本机环境说明与原版入口指针。
  - **Codex 专属适配**：由 `director.ps1` 自动生成 `agents/openai.yaml`（`display_name` 保持纯调用名风格 A，`short_description` 复用 `sources.json` 的精简简介），不影响 Antigravity 与 Alma。
- **`upstream/`**：存放外部 GitHub 仓库的**一字不改原版文件**，Agent 不直接扫描这里，确保上游更新零冲突、绝不覆盖本机定制。

## 2. 轻量型 vs 大型工具型分类规范

- **轻量型 Skill**（纯说明书 / 轻量脚本，如 `kkkk_*`、`one_unslop`）：全部内容放在本仓库（`upstream/` + `skills/`），换新电脑 clone 同步后即开即用。
- **大型工具型 Skill**（依赖庞大软件本体、二进制或 `node_modules`，如 `one_rea`、`one_game-anything`、`one_video-down`）：
  - **引擎本体**独立安装在 `D:\project_github\<项目名>`（不提交进本 Skill 仓库，保持总仓轻量）；
  - **说明书原版 + 艺名壳**放本仓库，同时在 `sources.json` 登记 `runtime`（`dir`、`requires`、`verify`、`install`），换新电脑后用 `director.ps1 -Doctor` 检查并一键指引安装。

## 3. 系列化命名铁律

每次新建或整合 Skill 时，**必须**归入一个系列并遵循统一命名格式：

- **格式**：`<series>_<skill-name>`（全小写，严格匹配 `^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$`）
  - **系列名与技能名之间**：固定使用**下划线 `_`**
  - **技能名内部多个英文词之间**：固定使用**连字符 `-`**
- **常用系列**：
  - `one`：个人自建与个人整合系列（例：`one_rea`、`one_game-anything`、`one_skill-director`）
  - `kkkk`：数字生命卡兹克系列（例：`kkkk_aihot`、`kkkk_storage-analyzer`）
  - 也可按用户要求新建其它系列前缀（并在 `sources.json` 的 `series` 中登记）。
- **自动起名**：当用户只说“做一个个人/某系列的 XX skill”而未指定具体名称时，Agent 应自动拟定 1–3 个最贴切的英文小写词并用 `-` 连接（如 `one_pdf-merger`、`one_screen-translate`）。

## 4. 入库、提交与同步闭环

每次新增、整合、改名或更新 Skill 后，必须完成以下闭环：

1. 在 `skills/one_skill-director/sources.json` 登记（外部记入 `external_skills`，纯本地记入 `local_skills`）。
2. 运行 `director.ps1 -GenReadme` 刷新总仓 `README.md`。
3. 运行 `sync-agents.ps1` 将变更同步给本机所有 Agent。
4. 在 Git 总仓中提交一条清晰的 commit（例如 `feat(one_xxx): add wrapper skill`），确保随时可 `git diff` / `Rollback`。
