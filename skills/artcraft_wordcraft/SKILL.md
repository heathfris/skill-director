---
name: artcraft_wordcraft
description: >-
  使用 ArtCraft 纯 Rust 文字处理与文档排版引擎 WordCraft（v0.15.2，Word 替代品）处理文档：支持 .docx/.doc（只读）/.pdf/.odt/.rtf/.html/.md/.tex/.txt/.json/.png/.xml 格式互转、读取文档页数/字数/结构、提取纯文本、将指定页渲染为 PNG 预览、通过无头脚本批量排版编辑并保存（支持修订记录与批注）、操作 Zotero 文献引用，或通过 MCP 驱动。当用户说「用 wordcraft」「转换 docx/pdf/md/tex」「提取 Word 文本/结构」「渲染 Word 页面图片」「批量排版修改 Word 文档」「用 ArtCraft 处理文档」时使用。
---

# artcraft_wordcraft

ArtCraft 纯 Rust 文字处理与文档排版套件（上游：[storytold/wordcraft](https://github.com/storytold/wordcraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\wordcraft`
- **推荐 CLI 入口**（自动配置 `WORDCRAFT_PROFILE_DIR`）：`D:\project_github\wordcraft\WordCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\wordcraft\.local\runtime\wordcraft-0.15.2-windows-x64-portable\wordcraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\wordcraft\Start-WordCraft.cmd`
- **MCP 服务**：`WordCraft-CLI.cmd mcp`（支持 `--connect HOST:PORT` 桥接运行中的应用，或 `--automation-read-root` / `--automation-write-root` 限制无头读写目录；若当前会话已接入 `wordcraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$wc = "D:\project_github\wordcraft\WordCraft-CLI.cmd"

# 1. 格式互转（支持 docx / doc[读] / pdf / odt / rtf / html / md / tex / txt / json / png / xml）
& $wc convert input.docx output.pdf --update-fields
& $wc convert input.docx output.md
& $wc convert input.docx output.pdf --markup   # 导出含批注与修订标记的 PDF

# 2. 查看文档统计信息（JSON）、提取纯文本、导出文档结构树
& $wc info input.docx
& $wc text input.docx
& $wc inspect input.docx

# 3. 将文档页面渲染为 PNG 预览（用于视觉验收排版效果）
& $wc render input.docx page1.png --page 1 --scale 2

# 4. 查看所有可编程排版命令并无头批量执行
& $wc commands --json
& $wc run --file input.docx --script edits.json --author "Editor" --save out.docx --save out.pdf

# 5. Zotero 文献引用操作（需 Zotero 运行中）
& $wc zotero refresh input.docx --save out.docx
```

## 注意事项

- 打开加密 Word 文档时，优先用 `--password-file PATH` 或环境变量 `WORDCRAFT_PASSWORD`，避免明文命令行参数泄露。
- 无纸张尺寸的 Markdown / HTML / TXT 转换默认跟随系统区域纸张（A4 / Letter）；如需跨机器固定纸张可设置 `WORDCRAFT_REGION=zh-CN` 或 `en-US`。
- 排版修改完成后，建议用 `render` 导出关键页 PNG 查看版面是否溢出或错位。
