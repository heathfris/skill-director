---
name: artcraft_wordcraft
description: >-
  使用 ArtCraft 纯 Rust 文字处理与文档排版引擎 WordCraft（Word 替代品）处理文档：支持 .docx/.doc（只读）/.pdf/.odt/.rtf/.html/.md/.tex/.txt/.json/.png/.xml 格式互转、读取文档页数/字数/结构、提取纯文本、将指定页渲染为 PNG 预览、通过无头脚本批量排版编辑并保存（支持修订记录与批注）、操作 Zotero 文献引用，或通过 MCP 驱动。当用户说「用 wordcraft」「转换 docx/pdf/md/tex」「提取 Word 文本/结构」「渲染 Word 页面图片」「批量排版修改 Word 文档」「用 ArtCraft 处理文档」时使用。多源联网深度调研写 PDF 报告用 kkkk_hv-analysis；文档排版与格式转换用本 skill。
---

# artcraft_wordcraft

- **优先 MCP**：若当前会话已连接 `wordcraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\wordcraft\WordCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` 查询；桌面端：`D:\project_github\wordcraft\Start-WordCraft.cmd`）。
- **质量与避坑**：排版修改后必须用 `render` 导出关键页 PNG 检查版面溢出；加密文档优先用 `--password-file` 或 `WORDCRAFT_PASSWORD`，勿明文传密码。
