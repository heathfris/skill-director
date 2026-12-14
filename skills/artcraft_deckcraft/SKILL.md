---
name: artcraft_deckcraft
description: >-
  使用 ArtCraft 纯 Rust 现代演示文稿与幻灯片引擎 DeckCraft（v0.20.0，PowerPoint / Keynote 替代品）：支持读写 .deckcraft 与 .pptx 文件、查看幻灯片/版式/主题元数据（info）、通过无头命令批量创建与修改幻灯片并保存（run）、将幻灯片页面及切换转场动画帧渲染为 PNG 预览（render / render-transition）、按扩展名转换导出格式（convert，如 PDF/PPTX），以及通过 MCP 或 --control 桥接实时应用。当用户说「用 deckcraft」「做 PPT / 演示文稿」「读取/转换 pptx」「把 PPT 渲染成 PNG 图片检查排版」「批量生成幻灯片」时使用。
---

# artcraft_deckcraft

ArtCraft 纯 Rust 开源演示文稿与幻灯片套件（上游：[storytold/deckcraft](https://github.com/storytold/deckcraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\deckcraft`
- **推荐 CLI 入口**：`D:\project_github\deckcraft\DeckCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\deckcraft\.local\runtime\deckcraft-0.20.0-windows-x64-portable\deckcraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\deckcraft\Start-DeckCraft.cmd`
- **MCP 服务**：`DeckCraft-CLI.cmd mcp`（stdio MCP 服务，或用 `app` 桥接 `deckcraft --control` 桌面端；若当前会话已接入 `deckcraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$dc = "D:\project_github\deckcraft\DeckCraft-CLI.cmd"

# 1. 查看演示文稿的幻灯片、版式与主题信息（JSON）
& $dc info slides.pptx

# 2. 查询所有可编程编辑命令与单条命令参数说明
& $dc commands
& $dc describe slide.new

# 3. 无头执行命令新建/编辑演示文稿并保存或导出
& $dc run --cmd 'slide.new={"title":"Q4 Review"}' --save q4.deckcraft
& $dc help run

# 4. 将幻灯片页面或转场过程渲染为 PNG 预览图（用于视觉验收每一页排版）
& $dc render slides.pptx --help
& $dc render-transition slides.pptx --help

# 5. 格式转换（按输出后缀自动识别，如 .pptx / .pdf / .deckcraft）
& $dc convert q4.deckcraft q4.pptx
& $dc convert q4.deckcraft q4.pdf
```

## 工作流建议

- 生成或修改 `.pptx` / `.deckcraft` 后，务必用 `render` 导出每页 PNG 预览图检查文字溢出、元素遮挡和留白对齐，再交付最终演示文稿。
- 编写自动化建页命令前，先运行 `commands` 和 `describe <cmd>` 核对参数字段。
