---
name: one_skill-director
description: >-
  Skill 统一总管（Git 总仓 + 纯净艺名壳 + 多 Agent 同步 + GitHub PR 流程）。支持系列命名校验（<series>_<kebab-case>）、一键入库（-Add）、上游并发更新（-Update）、改名（-Rename）、下架（-Remove）、回退（-Rollback）、引擎实跑体检（-Doctor）与 PR 提交（-PR）。当用户说「更新/检查/回退/改名/下架/同步/新建 skill」或「/one_skill-director」时使用。
---

# one_skill-director

- **总仓**：`D:\project_vibecoding\121326_skill-director`
- **主控脚本**：`skills/one_skill-director/scripts/director.ps1`（参数见脚本顶部 `param(...)`；**默认自动走 GitHub PR → 等 CI 绿灯 → 自动合并回 `main`**，想人工点合并加 `-NoMerge`，仅本地提交加 `-LocalOnly`）
- **自动化门禁（必跑）**：`pwsh -NoProfile -File tests/lint.ps1` 与 `pwsh -NoProfile -File tests/director.Tests.ps1`
- **仅余人工判断项**：用户未起名时自动拟 `<series>_<kebab-case>` 英文短名；外部艺名壳保持纯指针（绝不塞 CLI 代码块干扰 MCP 默认配置）；`-Add -Repo` 自动识别仓库有无 `SKILL.md`（有则建艺名壳追 commit，无则建本地 skill 追 GitHub Release）。
