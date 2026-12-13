---
name: artcraft_gridcraft
description: >-
  使用 ArtCraft 纯 Rust 高性能电子表格引擎 GridCraft（v0.16.1，Excel 替代品）处理表格：支持 .xlsx/.csv/.tsv/.json/.html/.pdf 格式互转、读取工作表/区域/图表/表名元数据、直接打印单元格区域与公式、命令行实时计算 Excel 公式（eval）、执行缓存值与 XLSX 往返保真校验（check）、通过 JSONL 脚本无头批量修改表格，或通过 MCP 驱动。当用户说「用 gridcraft」「转换 xlsx/csv/pdf」「命令行算 Excel 公式」「读取表格区域/公式」「校验表格公式结果」「批量生成或修改电子表格」时使用。
---

# artcraft_gridcraft

ArtCraft 纯 Rust 高性能电子表格套件（上游：[storytold/gridcraft](https://github.com/storytold/gridcraft)）。

## 本机环境与入口（Windows）

- **本地目录**：`D:\project_github\gridcraft`
- **推荐 CLI 入口**：`D:\project_github\gridcraft\GridCraft-CLI.cmd`
- **CLI 二进制**：`D:\project_github\gridcraft\.local\runtime\gridcraft-0.16.1-windows-x64-portable\gridcraft-cli.exe`
- **桌面 GUI 启动**：`D:\project_github\gridcraft\Start-GridCraft.cmd`
- **MCP 服务**：`GridCraft-CLI.cmd mcp`（支持 `--connect PORT` 桥接运行中的应用或 `--in FILE` 无头打开；若当前会话已接入 `gridcraft` MCP 工具可优先直调）

## 常用 CLI 命令

```powershell
$gc = "D:\project_github\gridcraft\GridCraft-CLI.cmd"

# 1. 查看工作簿信息（工作表、已用区域、表格、图表、命名区域）
& $gc info report.xlsx --json

# 2. 查看单元格内容或原始公式
& $gc cat report.xlsx --sheet Sheet1 --range A1:F20
& $gc cat report.xlsx --sheet Sheet1 --range A1:F20 --formulas

# 3. 命令行实时计算公式（可独立计算，也可基于已有工作簿上下文）
& $gc eval "=SUM(1,2,3)*10" --json
& $gc eval "=SUM(B2:B50)" --in report.xlsx --sheet Sales --json

# 4. 格式互转（按后缀自动识别：xlsx / csv / tsv / json / html / pdf）
& $gc convert report.xlsx report.pdf --sheet Summary
& $gc convert data.csv data.xlsx

# 5. 公式缓存值与 XLSX 往返保真校验（发现差异退出码为 1）
& $gc check report.xlsx --json

# 6. 查询支持的命令与内置函数，并无头批量改表
& $gc commands --json
& $gc functions --search VLOOKUP --json
& $gc run --in report.xlsx --script edits.jsonl --out report_out.xlsx --print A1:D10
```

## 工作流建议

- 修改复杂公式表后，务必执行 `check` 校验重算结果，并用 `cat --range ...` 或 `convert ... out.pdf` 复核输出。
- 批量编辑时先查 `commands --json` 确认准确 command ID 和参数结构，再编写 JSONL 脚本传给 `run --script`。
