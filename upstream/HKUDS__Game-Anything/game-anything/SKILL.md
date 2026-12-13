---
name: game-anything
description: >-
  使用 HKUDS/Game-Anything 框架把任意领域的真实知识与规则做成可玩的原创互动浏览器游戏（玩中学、寓教于乐），
  支持风格审批、灰盒试玩、可玩反馈迭代、自动视觉/规则验证、AI Agent 训练环境导出，以及为已有游戏（Minecraft、
  Civilization、Cities: Skylines、Stardew Valley、Terraria、GTA V）制作真实规则 Mod。
  当用户说「用 Game-Anything 做游戏」「把这个知识点做成游戏」「做个互动学习游戏」「play games learn anything」
  「给我的游戏做个知识 Mod」或恢复已有 Game-Anything 项目的试玩与评审时使用。
  不用于纯选择题测验、静态课件页面、无游戏交付物的普通编程任务或直接照搬现有游戏。
---

# One Game-Anything

整合自上游仓库 [HKUDS/Game-Anything](https://github.com/HKUDS/Game-Anything)（本地完整仓库位于 `D:\project_github\Game-Anything`）。

Every game must meet the [product rules](references/product-rules.md); work by the [working rules](references/working-rules.md).
In material published in this repository, describe references by genre and mechanism and put optional credits in the central acknowledgements. The product rules describe the reference-line exception for genre and style guidance. When a user names a reference, use it in the design process and in private notes for that user.

## Local Repository & CLI Setup

- **Local repository root**: `D:\project_github\Game-Anything`
- **Local Node.js runtime**: `F:\Backend\nodejs\node-v24.16.0-win-x64` (`node v24.16.0`, `npm 11.13.0`, added to user `PATH`)
- **Harness workflow guide**: `D:\project_github\Game-Anything\harness\README.md`
- **Host notes (browser / image / review)**: `D:\project_github\Game-Anything\integrations\HOSTS.md`
- **All 36 upstream sub-skills**: `D:\project_github\Game-Anything\harness\skills\`
- **CLI entry**: `D:\project_github\Game-Anything\harness\cli\ga.mjs`

### Prerequisites & Running `ga`

Game-Anything requires **Node.js >= 20.10.0** (and optionally **Python >= 3.10** for RL / `harness/agent-api/python`).

1. **Check environment first**:
   ```powershell
   node -v
   npm -v
   ```
   If `node` is not installed or not on `PATH`, inform the user to install Node.js 20.10+ (LTS) before running CLI commands.
2. **First-time dependency install** (if `D:\project_github\Game-Anything\node_modules` is missing):
   ```powershell
   Set-Location 'D:\project_github\Game-Anything'
   npm install
   npx --no-install playwright install chromium
   ```
3. **Invoking the CLI**:
   - From an installed game workspace (where `game-anything` is installed in `node_modules`): use `npx ga <command>` or `.\node_modules\.bin\ga <command>`.
   - Directly from the local source checkout `D:\project_github\Game-Anything`: use `node D:\project_github\Game-Anything\harness\cli\ga.mjs <command>` and pass the target game directory `<dir>`.
   - Confirm the CLI and browser work before building:
     ```powershell
     node D:\project_github\Game-Anything\harness\cli\ga.mjs help
     node D:\project_github\Game-Anything\harness\cli\ga.mjs doctor
     ```

## Entry Routing

- **New browser game from scratch**: follow the workflow below ([Clarify](#clarify) → [Show the look and play](#show-the-look-and-play) → [Verify and deliver](#verify-and-deliver)). For local workspace installation recipes, read `D:\project_github\Game-Anything\harness\skills\ga-start\references\first-local-install.md`.
- **Resume an existing project / checkpoint**: open the current build first, read the last owner verdict and any `production/STATE.md`, and follow `D:\project_github\Game-Anything\harness\skills\ga-start\references\recover-review.md`.
- **Mod / world / scenario inside an owned game** (Minecraft, Civilization, Cities: Skylines, GTA V, Stardew Valley, Terraria) or a `request.json` from the GameHub learn page: read and follow `D:\project_github\Game-Anything\harness\skills\ga-mod\SKILL.md` instead.

## Clarify

Use the [kickoff interview](references/interview.md). Ask one short message about choices that change the experience, with one recommended default per question and room for an answer in the owner's words.

- Choose a playable reference from the matching genre teardown in `D:\project_github\Game-Anything\harness\skills\ga-game-design\teardowns\` and record the genre, mechanism, teardown and comparison moment in `brief.md` and `design/concept.md`.
- Use the [acceptance protocol](references/acceptance.md) to choose the reference.
- Show playable style packs and a genre template whose loop fits. Compatible preview packs can guide the style review, greybox and provisional slice. Record the pack status and the owner's decision on the style, and check pack approval when applying the release contract.
- Use the team guide (`D:\project_github\Game-Anything\harness\skills\ga-roles\README.md`) to propose roles and tools that fit the game and the host.
- Filter the gallery with `ga styles --question --engine <engine> --lang <locale>`.
- Preview a team with `ga team <dir> --profile <draft-profile.json> --lang <locale>`.
- After confirmation, use `ga team <dir> --plan --profile <confirmed-profile.json>` to save the plan.
- Use [Craft routing](#craft-routing) to pick the sub-skills for those roles before their first build work.
- Capture the prompt and reply verbatim in `requirements.json.userWords`, including chosen option expansions. Map every decision to a checkable requirement. Mark delegated choices `assumed: true`.
- Run `ga spec-check <dir> --lint` on the frozen contract before applying the template. Keep requirements frozen until the owner approves a change.
- Use the announced defaults for an explicitly authorized provisional build and leave owner verdicts pending.

## Show the look and play

For a new directory, start with the runnable style review scaffold (see `D:\project_github\Game-Anything\harness\README.md`, section `#style-review-scaffold`). Use the platforms, locales and evidence requirements agreed in the brief.

**Look at every change.** Before building, run `ga doctor`. If it reports no browser, run `npx --no-install playwright install chromium` first; without it you cannot see the game. After each change a player can see, run `ga shots <dir>` and open the opening, mid-play and result images before the next change. Fix covered or clipped text, empty backdrops and unclear first moves you see there. A change you have not looked at is not done.

1. **Approve the style.** Mock up the title, world, main action and interface in the game's art style at each supported platform and shipped locale. Record the stills in `production/evidence/target-set.json`. Open `ga checkpoint <dir> style` and record the owner's actual response. Save the expanded art package for the greybox and slice (see `harness/README.md#checkpoint-commands`).
2. **Start from a template.** Read `D:\project_github\Game-Anything\harness\skills\ga-game-design\references\activity-first.md` and `D:\project_github\Game-Anything\harness\skills\ga-domain\SKILL.md`. After the owner approves the style, add the selected template to the game directory with:
   ```powershell
   ga init <dir> --adopt --id <id> --title "<title>" --template <family> --style <pack>
   ```
   Replace the sample rules and theme. Preserve a working action, feedback, result and retry. Record `domain` and the declared claims in `ga.json`. The knowledge claim needs `knowledgeGoal`. Follow `harness/README.md#catalogue-profile` for house release settings.
3. **Greybox.** Give a player about two minutes from start to a result and a retry. Use the first minute to observe whether a newcomer understands the goal, acts and reads the reply. Teach controls in the scene. Show the goal, prompt the first move at its object, show what changed and cue the next action. Use everyday words. Open `ga checkpoint <dir> greybox` and record the owner's response. Fix the action, prompt or feedback that caused a stall.
4. **Slice.** Finish a complete replayable loop, with clear results and the approved look. Show the visual reviewer openings on each declared platform and locale, plus mid-play and result. Watch a newcomer play with the normal guidance.
5. **Feedback.** Give the owner a playable link. Have them play the named reference first, then the candidate and record their attainment estimate, four grades and exact comments. Let those comments drive two or three playable rounds with build identities, mapped requirements, fixes and retests. For solo work, ask another player to review, or prepare a fresh review ticket with `ga session blind <dir> --host manual` and use a separate session. Keep owner grades and acceptance pending until the owner actually plays. For larger releases follow `D:\project_github\Game-Anything\harness\skills\ga-production\SKILL.md` to add content through the same data path.

At either checkpoint, append `--revision <revision> --verdict approve|revise --note "<owner's words>"` to record the response. If you use `--still <path>`, pass the same path when you open and record the review. Open a new revision after making the requested changes. Keep checkpoints, references and reviews in the local workspace. When verifying a package for distribution, use `--evidence-dir` for evidence stored outside the game directory. Package layout schema: `D:\project_github\Game-Anything\harness\kits\schemas\package-layout.json`.

## Craft routing

At clarify, note which of these problems the game needs to solve. Read the matching sub-skill under `D:\project_github\Game-Anything\harness\skills\` before the listed checkpoint and bring its checks or play evidence to the slice. One person can cover several rows. For an existing build, follow the row that matches the observed defect.

| Trigger | Role and timing | Sub-skill path (under `D:\project_github\Game-Anything\harness\skills\`) |
| --- | --- | --- |
| Scarce resources, rewards or a dominant action | Economy / Balance or Systems Design, before greybox tuning | `ga-economy-balance\SKILL.md` |
| Opponents, allies or autonomous cast with gameplay decisions | Gameplay Programming with Systems Design, before the first encounter | `ga-npc-behavior\SKILL.md` |
| Seeded maps, cases or encounters that affect play | Level Design and Engine / Tools Programming, before authoring the generator | `ga-procedural-content\SKILL.md` |
| Following camera, contact feedback or a decisive ceremony | Art Direction and Gameplay Programming, at the style review for framing and greybox for motion | `ga-camera-feel\SKILL.md` |
| Multiple input modes, touch layout or remapping | Gameplay Programming with UX and Accessibility, at the style review for layout and before greybox input | `ga-input-controls\SKILL.md` |
| Persistent runs, unlocks, Continue or a content migration | Gameplay and Build / Release Programming, before the first save format | `ga-save-progression\SKILL.md` |
| Turn-taking, co-op, rivalry or simultaneous moves across seats | Systems Design, Gameplay Programming and RL Environment Engineering, at clarify and greybox | `ga-multi-seat\SKILL.md` |
| Traversal, forces or contacts that decide outcomes | Gameplay Programming with RL Environment Engineering, before tuning the first maneuver | `ga-physics-tuning\SKILL.md` |

Other specialized sub-skills available in `D:\project_github\Game-Anything\harness\skills\`:
`ga-accessibility`, `ga-animation`, `ga-art-direction`, `ga-art-polish`, `ga-art-review`, `ga-assets`, `ga-audio`, `ga-blind-playtest`, `ga-build`, `ga-domain`, `ga-engine-godot`, `ga-engine-unity`, `ga-environment`, `ga-game-design`, `ga-level-design`, `ga-localization`, `ga-mod`, `ga-narrative`, `ga-performance`, `ga-playtest-research`, `ga-production`, `ga-qa`, `ga-release`, `ga-review`, `ga-roles`, `ga-start`, `ga-ux-flow`.

## Verify and deliver

Ship translated tables for the declared locales. With agent support, match seeded play between browser and headless, and supply legal actions, public observations, rewards, verifiers, difficulty levels, train and held-out seeds, random and informed baselines and a run card.
With the knowledge claim, keep sourced rules (see `D:\project_github\Game-Anything\harness\README.md#learning-and-agent-evidence`). If the requirements additionally claim learning, record the same player's first and fifth runs, randomized-rule ablation and a short transfer assessment outside the game.

The portfolio requires both claims, `zh-CN` and `en`, and evidence under `harness/README.md#catalogue-profile`.
Run `ga verify <dir>` on the candidate. Treat automated results as entry gates and diagnostics. Keep independent requirement, art and first-play evidence tied to that build. For delivery, provide the browser and headless launch commands, locale links, check results, the play-first record and the owner verdict. Any grade below B blocks release. When asked to publish, run `ga verify <dir> --profile portfolio --level auto` for Auto admission and confirm the [release conditions](references/acceptance.md#four-grades-and-the-release-floor).
