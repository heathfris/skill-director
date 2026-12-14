---
name: one_skill-director
description: >-
  Skill 统一总管（Git 总仓 + 纯净艺名壳 + 多 Agent 同步 + GitHub PR 流程）。支持系列命名校验（<series>_<kebab-case>）、一键入库（-Add）、上游并发更新（-Update）、改名（-Rename）、下架（-Remove）、回退（-Rollback）、引擎实跑体检（-Doctor）与 PR 提交（-PR）。当用户说「更新/检查/回退/改名/下架/同步/新建 skill」或「/one_skill-director」时使用。
---

# one_skill-director

- **总仓**：`D:\project_vibecoding\121326_skill-director`
- **主控脚本**：`skills/one_skill-director/scripts/director.ps1`（参数见脚本顶部 `param(...)`；变更默认加 `-PR` 走 GitHub PR 以便一键 Revert）
- **自动化门禁（必跑）**：`pwsh -NoProfile -File tests/lint.ps1` 与 `pwsh -NoProfile -File tests/director.Tests.ps1`
- **仅余人工判断项**：用户未起名时自动拟 `<series>_<kebab-case>` 英文短名；外部艺名壳保持纯指针（绝不塞 CLI 代码块干扰 MCP 默认配置）；大型软件本体放 `D:\project_github\<项目>` 并在 `sources.json` 记 `runtime`。
