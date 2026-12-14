---
name: artcraft_gridcraft
description: >-
  使用 ArtCraft 纯 Rust 高性能电子表格引擎 GridCraft（v0.16.1，Excel 替代品）处理表格：支持 .xlsx/.csv/.tsv/.json/.html/.pdf 格式互转、读取工作表/区域/图表/表名元数据、直接打印单元格区域与公式、命令行实时计算 Excel 公式（eval）、执行缓存值与 XLSX 往返保真校验（check）、通过 JSONL 脚本无头批量修改表格，或通过 MCP 驱动。当用户说「用 gridcraft」「转换 xlsx/csv/pdf」「命令行算 Excel 公式」「读取表格区域/公式」「校验表格公式结果」「批量生成或修改电子表格」时使用。
---

# artcraft_gridcraft

- **优先 MCP**：若当前会话已连接 `gridcraft` MCP，直接以服务端实时 Schema 为准调用，勿改动其默认配置。
- **无 MCP 走 CLI**：`D:\project_github\gridcraft\GridCraft-CLI.cmd`（完整子命令与实时参数用 `--help` / `commands` / `describe` 查询；桌面端：`D:\project_github\gridcraft\Start-GridCraft.cmd`）。
- **质量与避坑**：
- 修改公式后必须运行 `check` 验证缓存值与 XLSX 往返保真，并用 `cat` 或导出 PDF 核对结果。