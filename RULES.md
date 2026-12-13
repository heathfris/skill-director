# 跨 Agent 通用 Skill 规范（`one_skill-director`）

本文件适用于你使用的所有 AI Agent（Antigravity、Codex、Claude Code、Cursor、OpenCode、Alma 等）。

## 1. 唯一真源与目录架构

所有个人与外部整合的 Skill 统一维护在 Git 总仓 `D:\project_vibecoding\121326_skill-director`：

- **`skills/`**：实际同步给各 Agent 的技能目录（通过 `sync-agents.ps1` 以目录联接同步）。
  - **纯本地自建 Skill**：直接存放在 `skills/<series>_<name>/`。
  - **GitHub 外部整合 Skill**：采用**艺名壳（Wrapper）**模式，`skills/<series>_<name>/SKILL.md` 只保留调用名、中英文触发词、本机环境说明与原版入口指针；同时附带 `agents/openai.yaml` 配置 Codex 菜单显示名。
- **`upstream/`**：存放外部 GitHub 仓库的**一字不改原版文件**，Agent 不直接扫描这里，确保上游更新零冲突、绝不覆盖本机定制。

## 2. 系列化命名铁律

每次新建或整合 Skill 时，**必须**归入一个系列并遵循统一命名格式：

- **格式**：`<series>_<skill-name>`（全小写，严格匹配 `^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$`）
  - **系列名与技能名之间**：固定使用**下划线 `_`**
  - **技能名内部多个英文词之间**：固定使用**连字符 `-`**
- **常用系列**：
  - `one`：个人自建与个人整合系列（例：`one_rea`、`one_game-anything`、`one_skill-director`）
  - `kkkk`：数字生命卡兹克系列（例：`kkkk_aihot`、`kkkk_storage-analyzer`）
  - 也可按用户要求新建其它系列前缀（并在 `sources.json` 的 `series` 中登记）。
- **自动起名**：当用户只说“做一个个人/某系列的 XX skill”而未指定具体名称时，Agent 应自动拟定 1–3 个最贴切的英文小写词并用 `-` 连接（如 `one_pdf-merger`、`one_screen-translate`）。

## 3. 入库、提交与同步闭环

每次新增、整合、改名或更新 Skill 后，必须完成以下闭环：

1. 在 `skills/one_skill-director/sources.json` 登记（外部记入 `external_skills`，纯本地记入 `local_skills`）。
2. 为新 Skill 生成 `agents/openai.yaml`（设置清晰的 `interface.display_name`）。
3. 运行 `director.ps1 -GenReadme` 刷新总仓 `README.md`。
4. 运行 `sync-agents.ps1` 将变更同步给本机所有 Agent。
5. 在 Git 总仓中提交一条清晰的 commit（例如 `feat(one_xxx): add wrapper skill`），确保随时可 `git diff` / `Rollback`。
