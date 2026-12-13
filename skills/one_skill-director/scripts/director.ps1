param(
    [switch]$CheckOnly,
    [switch]$Update,
    [switch]$Force,
    [switch]$History,
    [switch]$Diff,
    [switch]$Rollback,
    [switch]$Rename,
    [switch]$Remove,
    [switch]$Doctor,
    [switch]$Sync,
    [switch]$GenReadme,
    [switch]$Push,
    [switch]$NoCommit,
    [switch]$NoSync,
    [string]$Skill,
    [string]$To,
    [string]$From,
    [int]$Limit = 15
)

$ErrorActionPreference = "Stop"
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$directorDir = Split-Path -Parent $scriptDir
$skillsDir = Split-Path -Parent $directorDir
$repoRoot = Split-Path -Parent $skillsDir
$sourcesPath = Join-Path $directorDir "sources.json"
$syncScript = Join-Path $repoRoot "sync-agents.ps1"
$readmePath = Join-Path $repoRoot "README.md"

if (-not (Test-Path $sourcesPath)) {
    throw "Missing sources.json at $sourcesPath"
}

$config = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
$headers = @{ "User-Agent" = "one_skill-director" }
$ghToken = ""
$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if ($ghCmd) {
    try {
        $tok = (& $ghCmd.Source auth token 2>$null | Out-String).Trim()
        if ($tok) {
            $ghToken = $tok
            $headers["Authorization"] = "Bearer $ghToken"
        }
    } catch { }
}

function Get-GitExe {
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    if ($config.git_exe -and (Test-Path $config.git_exe)) { return $config.git_exe }
    $fallbacks = @(
        "C:\Program Files\Git\cmd\git.exe",
        "C:\Program Files (x86)\Git\cmd\git.exe",
        "F:\Backend\Git\Git\cmd\git.exe"
    )
    foreach ($p in $fallbacks) {
        if (Test-Path $p) { return $p }
    }
    throw "未找到 git.exe：请先安装 Git 并加入 PATH，或在 sources.json 中设置 git_exe 路径。"
}

function Invoke-Git {
    param([string[]]$GitArgs)
    $git = Get-GitExe
    $output = & $git -C $repoRoot @GitArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "git $($GitArgs -join ' ') failed: $($output -join "`n")"
    }
    return $output
}

function Invoke-GitPush {
    if (-not $Push) { return }
    Write-Output "=== PUSHING TO ORIGIN ==="
    try {
        Invoke-Git -GitArgs @("push", "origin", "HEAD") | ForEach-Object { Write-Output $_ }
    } catch {
        Write-Warning "Default push failed (possibly stale proxy); retrying direct push without proxy..."
        Invoke-Git -GitArgs @("-c", "http.proxy=", "-c", "https.proxy=", "push", "origin", "HEAD") | ForEach-Object { Write-Output $_ }
    }
}

function Build-CodexMeta {
    $count = 0
    $entries = @()
    if ($config.local_skills) {
        foreach ($p in $config.local_skills.PSObject.Properties) {
            $entries += [PSCustomObject]@{ name = $p.Name; summary = $p.Value.summary }
        }
    }
    if ($config.external_skills) {
        foreach ($p in $config.external_skills.PSObject.Properties) {
            $entries += [PSCustomObject]@{ name = $p.Name; summary = $p.Value.summary }
        }
    }
    foreach ($e in $entries) {
        $skillDir = Join-Path $skillsDir $e.name
        if (-not (Test-Path $skillDir)) { continue }
        $agentsDir = Join-Path $skillDir "agents"
        New-Item -ItemType Directory -Path $agentsDir -Force | Out-Null
        $escapedSummary = ($e.summary -replace '\\', '\\' -replace '"', '\"')
        $yaml = "interface:`n  display_name: `"$($e.name)`"`n  short_description: `"$escapedSummary`"`n"
        [System.IO.File]::WriteAllText((Join-Path $agentsDir "openai.yaml"), $yaml, $utf8NoBom)
        $count++
    }
    Write-Output "[CODEX] Generated agents/openai.yaml for $count skill(s) (Style A: exact invoke name + concise summary)"
}

function Save-Sources {
    $jsonOut = $config | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($sourcesPath, $jsonOut, $utf8NoBom)
}

function Build-Readme {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("# One Skill Director — 个人多 Agent Skill 总仓")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("> 统一管理所有自建与外部整合的 AI Agent Skills。采用 **艺名壳（Wrapper）+ 原版隔离（Upstream）+ Git 版本控制 + 多 Agent 目录联接同步** 架构，实现调用名自由定制、上游零冲突更新、Git 随时回退与一键跨机迁移。")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## 架构一览")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('```text')
    [void]$sb.AppendLine("121326_skill-director/        (Git 唯一真源，支持 git log / diff / rollback)")
    [void]$sb.AppendLine("├── skills/                   (艺名壳 + 纯本地 skill，通过 Junction 同步给各 Agent)")
    [void]$sb.AppendLine("│   ├── one_skill-director/   (本总管 skill + sources.json + director.ps1)")
    [void]$sb.AppendLine("│   ├── one_rea/              (艺名壳 + 本机环境说明)")
    [void]$sb.AppendLine("│   └── ...                   (统一命名：<series>_<kebab-case>)")
    [void]$sb.AppendLine("├── upstream/                 (上游 GitHub 原版，一字不改，Agent 不直接扫描)")
    [void]$sb.AppendLine("├── RULES.md                  (跨 Agent 通用命名与维护规范)")
    [void]$sb.AppendLine("└── sync-agents.ps1           (一键同步至 Antigravity / Codex / Alma)")
    [void]$sb.AppendLine('```')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## 命名规范")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('- 统一采用全小写格式：**`<series>_<skill-name>`**（正则：`^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$`）')
    [void]$sb.AppendLine('- **系列名与技能名之间**用下划线 `_`；**技能名内部多词**用连字符 `-`（如 `one_rea`、`one_game-anything`、`kkkk_storage-analyzer`）')
    [void]$sb.AppendLine("- 完整规则见 [RULES.md](RULES.md)。")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## Skill 目录总览")
    [void]$sb.AppendLine("")

    # Collect all skills grouped by series
    $allRows = @()
    if ($config.local_skills) {
        foreach ($p in $config.local_skills.PSObject.Properties) {
            $v = $p.Value
            $allRows += [PSCustomObject]@{
                name        = $p.Name
                actual_name = '`' + $p.Name + '`'
                series      = $v.series
                type        = "本地自建"
                summary     = $v.summary
                source      = "Local"
                version     = "—"
            }
        }
    }
    if ($config.external_skills) {
        foreach ($p in $config.external_skills.PSObject.Properties) {
            $v = $p.Value
            $shortSha = if ($v.last_commit) { '`' + $v.last_commit.Substring(0, [Math]::Min(7, $v.last_commit.Length)) + '`' } else { '`pending`' }
            $repoUrl = "https://github.com/$($v.repo)/tree/$($v.branch)/$($v.subpath)"
            $upstreamMdRel = "$($v.upstream_dir)/SKILL.md"
            $actualLink = "[``$($v.upstream_name)``]($upstreamMdRel)"
            $allRows += [PSCustomObject]@{
                name        = $p.Name
                actual_name = $actualLink
                series      = $v.series
                type        = "艺名壳"
                summary     = $v.summary
                source      = "[$($v.repo)]($repoUrl)"
                version     = $shortSha
            }
        }
    }

    foreach ($sp in $config.series.PSObject.Properties) {
        $sKey = $sp.Name
        $sMeta = $sp.Value
        $rows = $allRows | Where-Object { $_.series -eq $sKey } | Sort-Object name
        if (-not $rows) { continue }

        [void]$sb.AppendLine("### $($sMeta.title)")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("$($sMeta.description)")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("| 调用名 | 实际 name | 类型 | 简介 | 上游来源 | 版本 |")
        [void]$sb.AppendLine("| :--- | :--- | :--- | :--- | :--- | :--- |")
        foreach ($r in $rows) {
            $link = "[``$($r.name)``](skills/$($r.name)/SKILL.md)"
            $summaryClean = ($r.summary -replace '\|', '\|')
            [void]$sb.AppendLine("| $link | $($r.actual_name) | $($r.type) | $summaryClean | $($r.source) | $($r.version) |")
        }
        [void]$sb.AppendLine("")
    }

    # Runtime dependencies section for heavy/engine-backed skills
    $heavyRows = @()
    if ($config.local_skills) {
        foreach ($p in $config.local_skills.PSObject.Properties) {
            if ($p.Value.runtime) { $heavyRows += [PSCustomObject]@{ name = $p.Name; runtime = $p.Value.runtime } }
        }
    }
    if ($config.external_skills) {
        foreach ($p in $config.external_skills.PSObject.Properties) {
            if ($p.Value.runtime) { $heavyRows += [PSCustomObject]@{ name = $p.Name; runtime = $p.Value.runtime } }
        }
    }
    if ($heavyRows.Count -gt 0) {
        [void]$sb.AppendLine("## 本地引擎依赖（大型工具型 Skill，换新电脑按需安装）")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("轻量型 Skill 克隆同步后即可直接使用；以下大型工具型 Skill 的软件本体独立存放在 ``D:\project_github\``（不入本仓库），换新电脑后运行 ``director.ps1 -Doctor`` 检查缺失项并按说明安装：")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("| Skill | 本地引擎目录 | 依赖 | 验证命令 |")
        [void]$sb.AppendLine("| :--- | :--- | :--- | :--- |")
        foreach ($h in ($heavyRows | Sort-Object name)) {
            $rt = $h.runtime
            [void]$sb.AppendLine("| ``$($h.name)`` | ``$($rt.dir)`` | $($rt.requires) | ``$($rt.verify)`` |")
        }
        [void]$sb.AppendLine("")
    }

    [void]$sb.AppendLine("## 常用命令")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('```powershell')
    [void]$sb.AppendLine('# 1. 只读体检：检查命名合规、未纳管 skill 与上游更新；-Doctor 检查本地引擎就绪状态')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -CheckOnly')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Doctor')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 2. 更新全部或单个上游 skill（仅更新 upstream/，不动艺名壳，自动 git commit 并同步各 Agent；加 -Push 同步推上 GitHub）')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Update -Push')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Update -Skill one_rea -Push')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 3. 查看 Git 版本历史与改动差异')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -History')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -History -Skill one_rea')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Diff -Skill one_rea')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 4. 更新不好用时一键回退 / 改艺名 / 下架 skill')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rollback -Skill one_rea -To <commit>')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rename -Skill <old_name> -To <new_name>')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Remove -Skill <name>')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 5. 新电脑迁移 / 重新同步所有本机 Agent')
    [void]$sb.AppendLine('pwsh -NoProfile -File "sync-agents.ps1"')
    [void]$sb.AppendLine('```')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("---")
    [void]$sb.AppendLine("*Auto-generated by `one_skill-director` on $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'))*")

    [System.IO.File]::WriteAllText($readmePath, $sb.ToString(), $utf8NoBom)
    Write-Output "[README] Regenerated $readmePath"
}

function Invoke-SyncAgents {
    if ($NoSync) { return }
    & pwsh -NoProfile -File $syncScript
    if ($LASTEXITCODE -ne 0) {
        throw "sync-agents.ps1 exited with code $LASTEXITCODE"
    }
}

# Default to -CheckOnly if no action flag supplied
if (-not ($CheckOnly -or $Update -or $History -or $Diff -or $Rollback -or $Rename -or $Remove -or $Doctor -or $Sync -or $GenReadme)) {
    $CheckOnly = $true
}

if ($Doctor) {
    Write-Output "=== LOCAL RUNTIME ENGINE CHECK ==="
    $all = @()
    if ($config.local_skills) {
        foreach ($p in $config.local_skills.PSObject.Properties) {
            if ($p.Value.runtime) { $all += [PSCustomObject]@{ name = $p.Name; runtime = $p.Value.runtime } }
        }
    }
    if ($config.external_skills) {
        foreach ($p in $config.external_skills.PSObject.Properties) {
            if ($p.Value.runtime) { $all += [PSCustomObject]@{ name = $p.Name; runtime = $p.Value.runtime } }
        }
    }
    $missing = 0
    foreach ($item in ($all | Sort-Object name)) {
        $rt = $item.runtime
        $ok = Test-Path $rt.dir
        if ($ok) {
            Write-Output "[READY]   $($item.name) -> $($rt.dir)  (verify: $($rt.verify))"
        } else {
            $missing++
            Write-Output "[MISSING] $($item.name) -> $($rt.dir)"
            Write-Output "          Install: $($rt.install)"
        }
    }
    Write-Output ""
    Write-Output "Summary: $($all.Count - $missing)/$($all.Count) heavy skill engine(s) ready. All light skills need no extra engine."
    exit 0
}

if ($Rename) {
    if (-not $Skill -or -not $To) {
        throw "-Rename requires -Skill <old_name> -To <new_name>"
    }
    if ($Skill -eq "one_skill-director") {
        throw "Cannot rename one_skill-director with itself."
    }
    if ($To -notmatch '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$') {
        throw "New name '$To' violates naming rule <series>_<kebab-case> (lowercase)."
    }
    $oldDir = Join-Path $skillsDir $Skill
    $newDir = Join-Path $skillsDir $To
    if (-not (Test-Path $oldDir)) { throw "Skill folder not found: $oldDir" }
    if (Test-Path $newDir) { throw "Target skill already exists: $newDir" }

    Rename-Item -Path $oldDir -NewName $To
    $newMd = Join-Path $newDir "SKILL.md"
    if (Test-Path $newMd) {
        $raw = Get-Content -Raw -Encoding UTF8 $newMd
        $escOld = [regex]::Escape($Skill)
        $updated = $raw -replace "(?m)^name:\s*$escOld\s*$", "name: $To"
        $updated = $updated -replace "(?m)^#\s*$escOld\s*$", "# $To"
        [System.IO.File]::WriteAllText($newMd, $updated, $utf8NoBom)
    }

    $newSeries = ($To -split '_', 2)[0]
    if ($config.external_skills.PSObject.Properties.Name -contains $Skill) {
        $entry = $config.external_skills.$Skill
        $entry.series = $newSeries
        $config.external_skills.PSObject.Properties.Remove($Skill)
        $config.external_skills | Add-Member -NotePropertyName $To -NotePropertyValue $entry
    } elseif ($config.local_skills.PSObject.Properties.Name -contains $Skill) {
        $entry = $config.local_skills.$Skill
        $entry.series = $newSeries
        $config.local_skills.PSObject.Properties.Remove($Skill)
        $config.local_skills | Add-Member -NotePropertyName $To -NotePropertyValue $entry
    } else {
        throw "Skill '$Skill' not found in sources.json"
    }

    Save-Sources
    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    if (-not $NoCommit) {
        Invoke-Git -GitArgs @("add", "-A") | Out-Null
        $status = Invoke-Git -GitArgs @("status", "--porcelain")
        if ($status) {
            Invoke-Git -GitArgs @("commit", "-m", "refactor(rename): $Skill -> $To") | ForEach-Object { Write-Output $_ }
        }
        Invoke-GitPush
    }
    Write-Output "[DONE] Renamed $Skill -> $To"
    exit 0
}

if ($Remove) {
    if (-not $Skill) {
        throw "-Remove requires -Skill <skill_name>"
    }
    if ($Skill -eq "one_skill-director") {
        throw "Refusing to remove one_skill-director itself."
    }
    $targetDir = Join-Path $skillsDir $Skill
    if (Test-Path $targetDir) {
        Remove-Item -Recurse -Force $targetDir
    }
    if ($config.external_skills.PSObject.Properties.Name -contains $Skill) {
        $upDir = Join-Path $repoRoot ($config.external_skills.$Skill.upstream_dir -replace '/', '\')
        if (Test-Path $upDir) { Remove-Item -Recurse -Force $upDir }
        $config.external_skills.PSObject.Properties.Remove($Skill)
    } elseif ($config.local_skills.PSObject.Properties.Name -contains $Skill) {
        $config.local_skills.PSObject.Properties.Remove($Skill)
    } else {
        throw "Skill '$Skill' not found in sources.json"
    }

    Save-Sources
    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    if (-not $NoCommit) {
        Invoke-Git -GitArgs @("add", "-A") | Out-Null
        $status = Invoke-Git -GitArgs @("status", "--porcelain")
        if ($status) {
            Invoke-Git -GitArgs @("commit", "-m", "chore(remove): remove skill $Skill") | ForEach-Object { Write-Output $_ }
        }
        Invoke-GitPush
    }
    Write-Output "[DONE] Removed skill $Skill (still recoverable via Git history)"
    exit 0
}

if ($GenReadme -and -not ($CheckOnly -or $Update -or $Rollback)) {
    Build-CodexMeta
    Build-Readme
    exit 0
}

if ($Sync -and -not ($CheckOnly -or $Update -or $Rollback)) {
    Invoke-SyncAgents
    exit 0
}

if ($History) {
    $gitArgs = @("log", "--date=short", "--pretty=format:%h | %ad | %s", "-n", "$Limit")
    if ($Skill) {
        $paths = @("skills/$Skill")
        if ($config.external_skills.PSObject.Properties.Name -contains $Skill) {
            $paths += $config.external_skills.$Skill.upstream_dir
        }
        $gitArgs += "--"
        $gitArgs += $paths
    }
    Write-Output "=== GIT HISTORY $(if ($Skill) { "($Skill)" } else { '(ALL)' }) ==="
    Invoke-Git -GitArgs $gitArgs | ForEach-Object { Write-Output $_ }
    exit 0
}

if ($Diff) {
    $baseRef = if ($From) { $From } else { "HEAD~1" }
    $gitArgs = @("diff", "--stat", "$baseRef..HEAD")
    if ($Skill) {
        $paths = @("skills/$Skill")
        if ($config.external_skills.PSObject.Properties.Name -contains $Skill) {
            $paths += $config.external_skills.$Skill.upstream_dir
        }
        $gitArgs += "--"
        $gitArgs += $paths
    }
    Write-Output "=== GIT DIFF SUMMARY ($baseRef..HEAD) ==="
    Invoke-Git -GitArgs $gitArgs | ForEach-Object { Write-Output $_ }
    exit 0
}

if ($Rollback) {
    if (-not $Skill) {
        throw "-Rollback requires -Skill <skill_name>"
    }
    $targetRef = if ($To) { $To } else { "HEAD~1" }
    $paths = @("skills/$Skill")
    $isExternal = $config.external_skills.PSObject.Properties.Name -contains $Skill
    if ($isExternal) {
        $paths += $config.external_skills.$Skill.upstream_dir
    }

    Write-Output "=== ROLLING BACK $Skill TO $targetRef ==="
    Invoke-Git -GitArgs (@("checkout", $targetRef, "--") + $paths) | Out-Null

    # Restore last_commit in sources.json if external skill existed in targetRef
    if ($isExternal) {
        try {
            $oldSourcesRaw = (Invoke-Git -GitArgs @("show", "${targetRef}:skills/one_skill-director/sources.json")) -join "`n"
            $oldSources = $oldSourcesRaw | ConvertFrom-Json
            if ($oldSources.external_skills.$Skill.last_commit) {
                $config.external_skills.$Skill.last_commit = $oldSources.external_skills.$Skill.last_commit
                $config.external_skills.$Skill.updated_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
                Save-Sources
            }
        } catch {
            Write-Warning "Could not read previous last_commit from $targetRef; files restored."
        }
    }

    Build-Readme
    Invoke-SyncAgents

    if (-not $NoCommit) {
        Invoke-Git -GitArgs @("add", "-A") | Out-Null
        $status = Invoke-Git -GitArgs @("status", "--porcelain")
        if ($status) {
            Invoke-Git -GitArgs @("commit", "-m", "rollback($Skill): restore from $targetRef") | ForEach-Object { Write-Output $_ }
        } else {
            Write-Output "No changes to commit."
        }
        Invoke-GitPush
    }
    Write-Output "[DONE] Rolled back $Skill to $targetRef."
    exit 0
}

# CheckOnly / Update flow
$trackedNames = @()
if ($config.local_skills) { $trackedNames += $config.local_skills.PSObject.Properties.Name }
if ($config.external_skills) { $trackedNames += $config.external_skills.PSObject.Properties.Name }

# 1. Naming & untracked audit
$namingRegex = '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$'
$skillFolders = Get-ChildItem -Path $skillsDir -Directory
$invalidNames = @()
$untracked = @()

foreach ($dir in $skillFolders) {
    if ($dir.Name -notmatch $namingRegex) {
        $invalidNames += $dir.Name
    }
    if ($dir.Name -notin $trackedNames) {
        $untracked += $dir.Name
    }
}

if ($invalidNames.Count -gt 0) {
    Write-Output "=== NAMING VIOLATIONS (expected <series>_<kebab-case>) ==="
    foreach ($n in $invalidNames) { Write-Output "  - $n" }
    Write-Output ""
}
if ($untracked.Count -gt 0) {
    Write-Output "=== UNTRACKED SKILLS IN REPO ==="
    foreach ($n in $untracked) { Write-Output "  - $n" }
    Write-Output ""
}

# 2. Check & optionally update external skills (ONLY touching upstream/)
$targetSkills = $config.external_skills.PSObject.Properties
if ($Skill) {
    $targetSkills = $targetSkills | Where-Object { $_.Name -eq $Skill }
    if (-not $targetSkills) {
        throw "External skill '$Skill' not found in sources.json"
    }
}

function Invoke-ApiJson {
    param([string]$Uri)
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            return Invoke-RestMethod -Uri $Uri -Headers $headers -TimeoutSec 30
        } catch {
            if ($attempt -eq 3) { throw }
            Start-Sleep -Seconds 2
        }
    }
}

function Download-ContentsDir {
    param(
        [string]$Repo,
        [string]$Sha,
        [string]$Subpath,
        [string]$OutDir
    )
    $cleanSub = $Subpath.Trim('/')
    $apiUrl = if ($cleanSub) {
        "https://api.github.com/repos/$Repo/contents/${cleanSub}?ref=$Sha"
    } else {
        "https://api.github.com/repos/$Repo/contents?ref=$Sha"
    }
    $items = Invoke-ApiJson -Uri $apiUrl
    if ($items -isnot [System.Array]) { $items = @($items) }
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

    foreach ($item in $items) {
        if ($item.type -eq "file") {
            $dstFile = Join-Path $OutDir $item.name
            $curlArgs = @("-fsSL", "--retry", "2", "--retry-max-time", "20", "--connect-timeout", "15", "--max-time", "45")
            if ($ghToken) {
                $fileUrl = "https://api.github.com/repos/$Repo/contents/$($item.path)?ref=$Sha"
                $curlArgs += @("-H", "Authorization: Bearer $ghToken", "-H", "Accept: application/vnd.github.raw", "-H", "User-Agent: one_skill-director", "-o", $dstFile, $fileUrl)
            } else {
                $curlArgs += @("-o", $dstFile, $item.download_url)
            }
            & curl.exe @curlArgs
            if ($LASTEXITCODE -ne 0) {
                throw "curl failed ($LASTEXITCODE) for $($item.path)"
            }
        } elseif ($item.type -eq "dir") {
            $childOut = Join-Path $OutDir $item.name
            Download-ContentsDir -Repo $Repo -Sha $Sha -Subpath $item.path -OutDir $childOut
        }
    }
}

function Fetch-SubpathFast {
    param(
        [string]$Repo,
        [string]$Sha,
        [string]$Subpath,
        [string]$DestinationDir
    )
    $stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("skill_stage_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    try {
        Download-ContentsDir -Repo $Repo -Sha $Sha -Subpath $Subpath -OutDir $stageDir
        New-Item -ItemType Directory -Path (Split-Path -Parent $DestinationDir) -Force | Out-Null
        if (Test-Path $DestinationDir) { Remove-Item -Recurse -Force $DestinationDir }
        Move-Item -Path $stageDir -Destination $DestinationDir
        return $true
    } finally {
        if (Test-Path $stageDir) { Remove-Item -Recurse -Force $stageDir -ErrorAction SilentlyContinue }
    }
}

$headCache = @{}
$extractedCache = @{}
$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("skill_director_" + [guid]::NewGuid().ToString("N"))

try {
    Write-Output "=== CHECKING UPSTREAM UPDATES ==="
    $updatedNames = @()

    foreach ($prop in $targetSkills) {
        $localName = $prop.Name
        $entry = $prop.Value
        $repoKey = "$($entry.repo)@$($entry.branch)"

        if (-not $headCache.ContainsKey($repoKey)) {
            $apiUrl = "https://api.github.com/repos/$($entry.repo)/commits/$($entry.branch)"
            $commitInfo = Invoke-ApiJson -Uri $apiUrl
            $headCache[$repoKey] = $commitInfo.sha
        }

        $latestSha = $headCache[$repoKey]
        $shortLatest = $latestSha.Substring(0, 7)
        $shortLocal = if ($entry.last_commit) { $entry.last_commit.Substring(0, [Math]::Min(7, $entry.last_commit.Length)) } else { "unknown" }

        if (-not $Force -and $entry.last_commit -eq $latestSha) {
            Write-Output "[UP-TO-DATE]       $localName ($shortLatest)"
            continue
        }

        Write-Output "[UPDATE AVAILABLE] $localName : $shortLocal -> $shortLatest ($repoKey)"
        if ($CheckOnly -and -not $Update) {
            continue
        }

        $upstreamDst = Join-Path $repoRoot ($entry.upstream_dir -replace '/', '\')

        # Fast path: fetch ONLY the target subpath files via GitHub Contents API + raw downloads
        $fetched = Fetch-SubpathFast -Repo $entry.repo -Sha $latestSha -Subpath $entry.subpath -DestinationDir $upstreamDst

        if (-not $fetched) {
            # Fallback for truncated gigantic trees: download repo ZIP once per repo@branch
            if (-not $extractedCache.ContainsKey($repoKey)) {
                if (-not (Test-Path $tempRoot)) { New-Item -ItemType Directory -Path $tempRoot | Out-Null }
                $safeKey = $repoKey -replace '[\\/:*?"<>|@]', '_'
                $zipPath = Join-Path $tempRoot "$safeKey.zip"
                $extractDir = Join-Path $tempRoot $safeKey
                $zipUrl = "https://github.com/$($entry.repo)/archive/refs/heads/$($entry.branch).zip"

                & curl.exe -fsSL --retry 3 -o $zipPath $zipUrl
                Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force
                $innerRoot = Get-ChildItem -Path $extractDir -Directory | Select-Object -First 1
                $extractedCache[$repoKey] = $innerRoot.FullName
            }

            $zipRepoRoot = $extractedCache[$repoKey]
            $sourceSubpath = if ($entry.subpath -and $entry.subpath -ne ".") {
                Join-Path $zipRepoRoot ($entry.subpath -replace '/', '\')
            } else {
                $zipRepoRoot
            }
            if (-not (Test-Path $sourceSubpath)) {
                Write-Warning "Subpath '$($entry.subpath)' not found in $repoKey; skipping $localName"
                continue
            }
            New-Item -ItemType Directory -Path (Split-Path -Parent $upstreamDst) -Force | Out-Null
            if (Test-Path $upstreamDst) { Remove-Item -Recurse -Force $upstreamDst }
            Copy-Item -Recurse -Force $sourceSubpath $upstreamDst
        }

        $entry.last_commit = $latestSha
        $entry.updated_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        $updatedNames += "$localName($shortLocal->$shortLatest)"
        Write-Output "[UPDATED UPSTREAM] $localName -> $shortLatest (wrapper untouched)"
    }

    if ($Update -and $updatedNames.Count -gt 0) {
        Save-Sources
        Build-Readme
        Invoke-SyncAgents

        if (-not $NoCommit) {
            Invoke-Git -GitArgs @("add", "-A") | Out-Null
            $status = Invoke-Git -GitArgs @("status", "--porcelain")
            if ($status) {
                $msg = "update: $($updatedNames -join ', ')"
                Invoke-Git -GitArgs @("commit", "-m", $msg) | ForEach-Object { Write-Output $_ }
            }
            Invoke-GitPush
        }
    }
}
finally {
    if (Test-Path $tempRoot) {
        Remove-Item -Recurse -Force $tempRoot -ErrorAction SilentlyContinue
    }
}
