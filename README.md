# One Skill Director — 个人多 Agent Skill 总仓

> 统一管理所有自建与外部整合的 AI Agent Skills。采用 **艺名壳（Wrapper）+ 原版隔离（Upstream）+ Git 版本控制 + 多 Agent 自动同步** 架构，实现调用名自由定制、上游零冲突更新、Git 随时回退与一键跨机迁移。

## 架构一览

```text
121326_skill-director/        (Git 唯一真源，支持 git log / diff / rollback)
├── skills/                   (艺名壳 + 纯本地 skill，自动同步给各 Agent)
│   ├── one_skill-director/   (本总管 skill + sources.json + director.ps1)
│   ├── one_rea/              (艺名壳 + 本机环境说明)
│   └── ...                   (统一命名：<series>_<kebab-case>)
├── upstream/                 (上游 GitHub 原版，一字不改，Agent 不直接扫描)
├── tests/                    (lint.ps1 + director.Tests.ps1，PR CI 自动门禁)
└── sync-agents.ps1           (一键同步至 Antigravity / Codex / Alma)
```

## 命名与门禁

- 全小写格式：**`<series>_<skill-name>`**（由 `tests/lint.ps1` 与 GitHub Actions CI 强制校验，外部艺名壳严禁掺杂 CLI 代码块干扰 MCP）
- 所有变更默认自动走 **GitHub Pull Request → CI 绿灯 → 自动合并回 `main`**（人工点合并加 `-NoMerge`，仅本地提交加 `-LocalOnly`），便于审阅与一键 Revert。

## Skill 目录总览

### 个人系列 (one)

个人定制工具、自建工作流与精选外部能力整合

| 调用名 | 实际 name | 类型 | 简介 | 上游来源 | 版本 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| [`one_game-anything`](skills/one_game-anything/SKILL.md) | [`game-anything`](upstream/HKUDS__Game-Anything/game-anything/SKILL.md) | 艺名壳 | 把任意领域的真实知识与规则做成可玩的原创互动浏览器学习游戏或热门游戏 Mod | [HKUDS/Game-Anything](https://github.com/HKUDS/Game-Anything/tree/main/harness/skills/game-anything) | `5583153` |
| [`one_rea`](skills/one_rea/SKILL.md) | [`reverse-engineer-anything`](upstream/morluto__rea/reverse-engineer-anything/SKILL.md) | 艺名壳 | 深度逆向工程与反编译取证工具（支持原生二进制/Electron·ASAR/.NET/APK/固件/Web 静态与运行时分析；若要净室复刻整个应用优先用 artcraft_craft-anything） | [morluto/rea](https://github.com/morluto/rea/tree/main/.agents/skills/reverse-engineer-anything) | `a57e168` |
| [`one_skill-director`](skills/one_skill-director/SKILL.md) | `one_skill-director` | 本地自建 | Skill 统一总管：艺名壳架构、上游检查与无冲突更新、Git 历史/Diff/一键回退、多 Agent 同步与 README 生成 | Local | — |
| [`one_unslop`](skills/one_unslop/SKILL.md) | [`unslop`](upstream/heydamir__unslop/unslop/SKILL.md) | 艺名壳 | 去除页面 AI 味，按间距、配色、图标、文案、排版与动效系统化打磨 React/Tailwind/HTML 界面 | [heydamir/unslop](https://github.com/heydamir/unslop/tree/main/skills/unslop) | `896748a` |
| [`one_video-down`](skills/one_video-down/SKILL.md) | `one_video-down` | 本地自建 | 基于本地 yt-dlp 下载 YouTube（油管）、B站等最高画质视频并自动合并音视频，支持提取音频（Download videos/audio via yt-dlp） | [yt-dlp/yt-dlp](https://github.com/yt-dlp/yt-dlp) | `v2026.12.12` |

### 卡兹克系列 (kkkk)

数字生命卡兹克（Khazix）开源研究、写作与效率工具系列

| 调用名 | 实际 name | 类型 | 简介 | 上游来源 | 版本 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| [`kkkk_aihot`](skills/kkkk_aihot/SKILL.md) | [`aihot`](upstream/KKKKhazix__khazix-skills/aihot/SKILL.md) | 艺名壳 | 实时查询 AIHOT（aihot.news）中文 AI 资讯、日报、热点来龙去脉与大模型排行 | [KKKKhazix/khazix-skills](https://github.com/KKKKhazix/khazix-skills/tree/main/aihot) | `d7d6b2b` |
| [`kkkk_hv-analysis`](skills/kkkk_hv-analysis/SKILL.md) | [`hv-analysis`](upstream/KKKKhazix__khazix-skills/hv-analysis/SKILL.md) | 艺名壳 | 纵轴讲因果演进、横轴做竞品对比的联网深度研究，输出万字级 PDF/Markdown 报告 | [KKKKhazix/khazix-skills](https://github.com/KKKKhazix/khazix-skills/tree/main/hv-analysis) | `d7d6b2b` |
| [`kkkk_khazix-writer`](skills/kkkk_khazix-writer/SKILL.md) | [`khazix-writer`](upstream/KKKKhazix__khazix-skills/khazix-writer/SKILL.md) | 艺名壳 | 数字生命卡兹克风格的公众号长文写作、续写与素材成稿 | [KKKKhazix/khazix-skills](https://github.com/KKKKhazix/khazix-skills/tree/main/khazix-writer) | `d7d6b2b` |
| [`kkkk_leader`](skills/kkkk_leader/SKILL.md) | [`leader`](upstream/KKKKhazix__khazix-skills/leader/SKILL.md) | 艺名壳 | 把一句话想法拆成 AI Agent 可独立执行的 /goal 任务书与并行分工方案 | [KKKKhazix/khazix-skills](https://github.com/KKKKhazix/khazix-skills/tree/main/leader) | `d7d6b2b` |
| [`kkkk_neat-freak`](skills/kkkk_neat-freak/SKILL.md) | [`neat-freak`](upstream/KKKKhazix__khazix-skills/neat-freak/SKILL.md) | 艺名壳 | 开发完成后同步项目文档、规则文件与记忆到代码真实现状并清理临时文件 | [KKKKhazix/khazix-skills](https://github.com/KKKKhazix/khazix-skills/tree/main/neat-freak) | `d7d6b2b` |
| [`kkkk_storage-analyzer`](skills/kkkk_storage-analyzer/SKILL.md) | [`storage-analyzer`](upstream/KKKKhazix__khazix-skills/storage-analyzer/SKILL.md) | 艺名壳 | 跨平台只读磁盘占用扫描，三级清理建议与可交互 HTML 报告 | [KKKKhazix/khazix-skills](https://github.com/KKKKhazix/khazix-skills/tree/main/storage-analyzer) | `d7d6b2b` |

### ArtCraft 纯 Rust 套件 (artcraft)

ArtCraft 团队纯 Rust 开源办公、音视频、3D 贴图、CAD 制图与净室复刻套件（便携版 GUI + CLI + MCP）

| 调用名 | 实际 name | 类型 | 简介 | 上游来源 | 版本 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| [`artcraft_anicraft`](skills/artcraft_anicraft/SKILL.md) | `artcraft_anicraft` | 本地自建 | 纯 Rust 2D 矢量与逐帧动画工具（Adobe Animate 替代，专攻 2D 矢量动画/解析 .fla/透明 GIF·APNG·WebP 动图；视频剪辑用 filmcraft，特效合成用 effectcraft） | [storytold/anicraft](https://github.com/storytold/anicraft) | `v0.3.0` |
| [`artcraft_cadcraft`](skills/artcraft_cadcraft/SKILL.md) | `artcraft_cadcraft` | 本地自建 | 纯 Rust 现代 2D/3D CAD 工程制图与建模工具（AutoCAD 替代）：支持 DXF/DWG/DWT 图纸信息解析、无头导出 SVG/PNG/PDF 及脚本自动绘图修改 | [storytold/cadcraft](https://github.com/storytold/cadcraft) | `v0.16.0` |
| [`artcraft_craft-anything`](skills/artcraft_craft-anything/SKILL.md) | `artcraft_craft-anything` | 本地自建 | 开源“净室”软件复刻引擎（偏重净室分析报告 + 驱动 Agent 从零复刻应用/网站/游戏；若只需深度逆向/反编译取证优先用 one_rea） | [storytold/craft-anything](https://github.com/storytold/craft-anything) | `v0.4.0` |
| [`artcraft_deckcraft`](skills/artcraft_deckcraft/SKILL.md) | `artcraft_deckcraft` | 本地自建 | 纯 Rust 现代演示文稿与幻灯片工具（PowerPoint 替代）：支持 .deckcraft/.pptx 读写与格式转换、命令行批量建页编辑、幻灯片与转场动画 PNG 预览渲染及 MCP 驱动 | [storytold/deckcraft](https://github.com/storytold/deckcraft) | `v0.20.0` |
| [`artcraft_effectcraft`](skills/artcraft_effectcraft/SKILL.md) | `artcraft_effectcraft` | 本地自建 | 纯 Rust 动态图形与视觉特效合成工具（After Effects 替代，专攻特效合成/片头动效/表达式/3D 摄像机；多段剪辑用 filmcraft，2D 逐帧动图用 anicraft） | [storytold/effectcraft](https://github.com/storytold/effectcraft) | `v0.26.0` |
| [`artcraft_filmcraft`](skills/artcraft_filmcraft/SKILL.md) | `artcraft_filmcraft` | 本地自建 | 纯 Rust 专业非线性视频剪辑与后期软件（Premiere 替代，专攻多段视频剪辑/调色/导片；特效合成用 effectcraft，2D 矢量动图用 anicraft） | [storytold/filmcraft](https://github.com/storytold/filmcraft) | `v0.17.1` |
| [`artcraft_gridcraft`](skills/artcraft_gridcraft/SKILL.md) | `artcraft_gridcraft` | 本地自建 | 纯 Rust 高性能电子表格工具（Excel 替代）：支持 .xlsx/.csv/.json/.html/.pdf 互转、命令行实时公式求值、区域读取、重算保真校验及脚本批量改表 | [storytold/gridcraft](https://github.com/storytold/gridcraft) | `v0.16.1` |
| [`artcraft_soundcraft`](skills/artcraft_soundcraft/SKILL.md) | `artcraft_soundcraft` | 本地自建 | 纯 Rust 数字音频工作站 DAW（录音/MIDI/混音）：支持音频元数据探测、重采样/改位深/响度归一化、内置插件查询及多轨工程命令行批处理 | [storytold/soundcraft](https://github.com/storytold/soundcraft) | `v0.17.1` |
| [`artcraft_texturecraft`](skills/artcraft_texturecraft/SKILL.md) | `artcraft_texturecraft` | 本地自建 | 纯 Rust 3D PBR 材质贴图绘制与烘焙工具（Substance Painter 替代）：支持 GLB/FBX/OBJ/USD 网格导入、法线/AO 贴图烘焙、PBR 通道导出与 3D 路径追踪渲染 | [storytold/texturecraft](https://github.com/storytold/texturecraft) | `v0.3.2` |
| [`artcraft_wordcraft`](skills/artcraft_wordcraft/SKILL.md) | `artcraft_wordcraft` | 本地自建 | 纯 Rust 文字处理与 Word 排版工具（Word 替代）：支持 .docx/.pdf/.md/.html/.tex 格式互转、提取文本与结构、渲染页面 PNG、无头批量排版及 Zotero 文献引用 | [storytold/wordcraft](https://github.com/storytold/wordcraft) | `v0.15.2` |

## 本地引擎依赖（大型工具型 Skill，换新电脑按需安装）

轻量型 Skill 克隆同步后即可直接使用；以下大型工具型 Skill 的软件本体独立存放在 `D:\project_github\`（不入本仓库），换新电脑后运行 `director.ps1 -Doctor` 检查并验证可执行状态：

| Skill | 本地引擎目录 | 依赖 | 验证命令 |
| :--- | :--- | :--- | :--- |
| `artcraft_anicraft` | `D:\project_github\anicraft` | AniCraft Windows 便携版（v0.3.0，含 anicraft-cli.exe） | `D:\project_github\anicraft\AniCraft-CLI.cmd --version` |
| `artcraft_cadcraft` | `D:\project_github\cadcraft` | CADCraft Windows 便携版（v0.16.0，含 cadcraft-cli.exe） | `D:\project_github\cadcraft\cadcraft-cli.exe --version` |
| `artcraft_craft-anything` | `D:\project_github\craft-anything` | Craft Anything Windows 便携版（v0.4.0，含 craft-anything-cli.exe） | `D:\project_github\craft-anything\CraftAnything-CLI.cmd --version` |
| `artcraft_deckcraft` | `D:\project_github\deckcraft` | DeckCraft Windows 便携版（v0.20.0，含 deckcraft-cli.exe） | `D:\project_github\deckcraft\DeckCraft-CLI.cmd --version` |
| `artcraft_effectcraft` | `D:\project_github\effectcraft` | EffectCraft Windows 便携版（v0.26.0，含 effectcraft-cli.exe） | `D:\project_github\effectcraft\EffectCraft-CLI.cmd --version` |
| `artcraft_filmcraft` | `D:\project_github\filmcraft` | FilmCraft Windows 便携版（v0.17.1，含 filmcraft-cli.exe） | `D:\project_github\filmcraft\FilmCraft-CLI.cmd --version` |
| `artcraft_gridcraft` | `D:\project_github\gridcraft` | GridCraft Windows 便携版（v0.16.1，含 gridcraft-cli.exe） | `D:\project_github\gridcraft\GridCraft-CLI.cmd version` |
| `artcraft_soundcraft` | `D:\project_github\soundcraft` | SoundCraft Windows 便携版（v0.17.1，含 soundcraft-cli.exe） | `D:\project_github\soundcraft\SoundCraft-CLI.cmd --version` |
| `artcraft_texturecraft` | `D:\project_github\texturecraft` | TextureCraft Windows 便携版（v0.3.2，含 texturecraft-cli.exe） | `D:\project_github\texturecraft\TextureCraft-CLI.cmd --version` |
| `artcraft_wordcraft` | `D:\project_github\wordcraft` | WordCraft Windows 便携版（v0.15.2，含 wordcraft-cli.exe） | `D:\project_github\wordcraft\WordCraft-CLI.cmd --version` |
| `one_game-anything` | `D:\project_github\Game-Anything` | Node.js >=20.10.0 + Playwright Chromium | `node D:\project_github\Game-Anything\harness\cli\ga.mjs doctor` |
| `one_rea` | `D:\project_github\rea` | Node.js >=24.22.1 + rea-agents + MCP 配置 | `rea --version` |
| `one_video-down` | `D:\project_github\yt-dlp` | yt-dlp + ffmpeg | `D:\project_github\yt-dlp\yt-dlp.exe --version` |

## 常用命令

```powershell
# 1. 只读体检：命名校验 + 三端野生 skill 巡检 + 上游说明书与本地引擎新版检查
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -CheckOnly
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Doctor
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Doctor -SyncVersions

# 2. 并发拉取上游更新（支持单/多 skill；默认自动走 GitHub PR -> 等 CI 绿灯 -> 自动合并并切回 main）
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Update
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Update -Skill one_rea,one_unslop
# （若只想开 PR 人工点合并，加 -NoMerge；若仅本地提交不推远程，加 -LocalOnly）

# 3. 一键入库新 skill（支持粘贴 GitHub URL、自动提取简介、-FromPath 收编本地野生 skill）
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Add -Skill one_demo -Summary "简介"
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Add -Skill one_xxx -Repo https://github.com/owner/repo
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Add -Skill one_local -FromPath "C:\path\to\wild-skill"

# 4. 运行本地门禁校验（与 GitHub Actions CI 一致）
pwsh -NoProfile -File "tests\lint.ps1"
pwsh -NoProfile -File "tests\director.Tests.ps1"

# 5. Git 历史 / 差异 / 一键回退（含已删除 skill 复活）/ 改艺名 / 下架
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -History -Skill one_rea
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Diff -Skill one_rea
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rollback -Skill one_rea -To <commit>
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rename -Skill <old> -To <new>
pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Remove -Skill <name>

# 6. 新电脑迁移 / 重新同步所有本机 Agent
pwsh -NoProfile -File "sync-agents.ps1"
```

---
*Auto-generated by `one_skill-director` on 2026-12-15 13:31:29 +08:00*
