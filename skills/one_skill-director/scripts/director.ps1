param(
    [switch]$CheckOnly,
    [switch]$Update,
    [switch]$Add,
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
    [switch]$PR,
    [switch]$LocalOnly,
    [switch]$NoMerge,
    [switch]$NoCommit,
    [switch]$NoSync,
    [switch]$SkipEngineCheck,
    [string]$Skill,
    [string]$Repo,
    [string]$Subpath,
    [string]$Branch = "main",
    [string]$Summary,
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

function Invoke-GitPublish {
    param([string]$CommitMsg = "chore(skills): automated skill-director update")
    if ($NoCommit) { return }

    # Always run local lint gate before committing/publishing
    $lintFile = Join-Path $repoRoot "tests\lint.ps1"
    if (Test-Path $lintFile) {
        $lintOut = & pwsh -NoProfile -File $lintFile -RepoRoot $repoRoot 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "Local lint failed before commit:`n$($lintOut -join "`n")"
        }
    }

    Invoke-Git -GitArgs @("add", "-A") | Out-Null
    $status = Invoke-Git -GitArgs @("status", "--porcelain")
    if (-not $status) {
        Write-Output "No changes to commit."
        return
    }

    # LocalOnly mode (used by tests or offline edits): commit directly on current branch without remote PR
    if ($LocalOnly) {
        Invoke-Git -GitArgs @("commit", "-m", $CommitMsg) | ForEach-Object { Write-Output $_ }
        if ($Push) {
            Invoke-Git -GitArgs @("push", "origin", "HEAD") | ForEach-Object { Write-Output $_ }
        }
        return
    }

    # Default workflow: branch -> commit -> push -> GitHub PR -> wait CI -> auto-merge -> return to main
    $origBranch = (& (Get-GitExe) -C $repoRoot rev-parse --abbrev-ref HEAD).Trim()
    $workBranch = $origBranch
    if ($origBranch -eq "main" -or $origBranch -eq "master") {
        $workBranch = "chore/director-" + (Get-Date -Format "yyyyMMdd-HHmmss")
        Invoke-Git -GitArgs @("checkout", "-b", $workBranch) | Out-Null
    }

    Invoke-Git -GitArgs @("commit", "-m", $CommitMsg) | ForEach-Object { Write-Output $_ }

    if (-not $ghCmd) {
        Write-Warning "gh CLI not found; committed locally on branch '$workBranch'."
        return
    }

    Write-Output "=== PUSHING BRANCH $workBranch & OPENING GITHUB PR ==="
    Invoke-Git -GitArgs @("push", "-u", "origin", $workBranch) | ForEach-Object { Write-Output $_ }

    $prUrl = (& $ghCmd.Source pr create --base main --head $workBranch --title $CommitMsg --body "Automated PR created by ``one_skill-director``. Verified by local lint and GitHub Actions CI. One-click Revert available on GitHub." 2>&1 | Out-String).Trim()
    Write-Output "[PR CREATED] $prUrl"

    if ($NoMerge) {
        Write-Output "[INFO] -NoMerge specified; PR left open for manual merge."
        return
    }

    Write-Output "=== WAITING FOR GITHUB ACTIONS CI ==="
    Start-Sleep -Seconds 4
    & $ghCmd.Source pr checks $workBranch --watch --interval 5
    if ($LASTEXITCODE -ne 0) {
        throw "GitHub Actions CI failed on PR ($prUrl); merge aborted so main stays clean."
    }

    Write-Output "=== CI PASSED: AUTO-MERGING PR & SYNCING MAIN ==="
    & $ghCmd.Source pr merge $workBranch --merge --delete-branch
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to merge PR ($prUrl)"
    }
    Invoke-Git -GitArgs @("checkout", "main") | Out-Null
    Invoke-Git -GitArgs @("pull", "--ff-only", "origin", "main") | Out-Null
    Write-Output "[MERGED] $prUrl -> main (revert anytime on GitHub)"
}

function Invoke-ApiJson {
    param([string]$Uri)
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            return Invoke-RestMethod -Uri $Uri -Headers $headers -TimeoutSec 25
        } catch {
            if ($attempt -eq 3) { throw }
            Start-Sleep -Seconds 1
        }
    }
}

function Resolve-TargetPath {
    param([string]$RawPath)
    if (-not $RawPath) { return $RawPath }
    $expanded = $RawPath
    if ($expanded -eq "~") {
        $expanded = $HOME
    } elseif ($expanded -match '^[~][/\\](.*)$') {
        $expanded = Join-Path $HOME ($Matches[1] -replace '/', '\')
    }
    return [Environment]::ExpandEnvironmentVariables($expanded)
}

function Collect-ContentsFiles {
    param(
        [string]$RepoName,
        [string]$Sha,
        [string]$Sub,
        [string]$RelBase = ""
    )
    $cleanSub = $Sub.Trim('/')
    $apiUrl = if ($cleanSub) {
        "https://api.github.com/repos/$RepoName/contents/${cleanSub}?ref=$Sha"
    } else {
        "https://api.github.com/repos/$RepoName/contents?ref=$Sha"
    }
    $items = Invoke-ApiJson -Uri $apiUrl
    if ($items -isnot [System.Array]) { $items = @($items) }

    $list = @()
    foreach ($item in $items) {
        $rel = if ($RelBase) { "$RelBase/$($item.name)" } else { $item.name }
        if ($item.type -eq "file") {
            $list += [PSCustomObject]@{
                path         = $item.path
                rel          = $rel
                download_url = $item.download_url
            }
        } elseif ($item.type -eq "dir") {
            $list += Collect-ContentsFiles -RepoName $RepoName -Sha $Sha -Sub $item.path -RelBase $rel
        }
    }
    return $list
}

function Fetch-SubpathFast {
    param(
        [string]$RepoName,
        [string]$Sha,
        [string]$Sub,
        [string]$DestinationDir
    )
    $files = Collect-ContentsFiles -RepoName $RepoName -Sha $Sha -Sub $Sub
    if (-not $files -or $files.Count -eq 0) {
        throw "No files found under '$Sub' in $RepoName@$Sha"
    }

    $stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("skill_stage_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    try {
        # Pre-create directories so parallel workers never race on mkdir
        foreach ($f in $files) {
            $parent = Split-Path -Parent (Join-Path $stageDir ($f.rel -replace '/', '\'))
            if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        }

        $tokCopy = $ghToken
        $errors = $files | ForEach-Object -ThrottleLimit 8 -Parallel {
            $f = $_
            $dstFile = Join-Path $using:stageDir ($f.rel -replace '/', '\')
            $curlArgs = @("-fsSL", "--retry", "2", "--retry-max-time", "20", "--connect-timeout", "15", "--max-time", "45")
            if ($using:tokCopy) {
                $fileUrl = "https://api.github.com/repos/$($using:RepoName)/contents/$($f.path)?ref=$($using:Sha)"
                $curlArgs += @("-H", "Authorization: Bearer $($using:tokCopy)", "-H", "Accept: application/vnd.github.raw", "-H", "User-Agent: one_skill-director", "-o", $dstFile, $fileUrl)
            } else {
                $curlArgs += @("-o", $dstFile, $f.download_url)
            }
            & curl.exe @curlArgs 2>$null
            if ($LASTEXITCODE -ne 0) {
                "curl failed ($LASTEXITCODE) for $($f.path)"
            }
        }

        if ($errors) {
            throw "Parallel download error(s): $($errors -join '; ')"
        }

        New-Item -ItemType Directory -Path (Split-Path -Parent $DestinationDir) -Force | Out-Null
        if (Test-Path $DestinationDir) { Remove-Item -Recurse -Force $DestinationDir }
        Move-Item -Path $stageDir -Destination $DestinationDir
        return $true
    } finally {
        if (Test-Path $stageDir) { Remove-Item -Recurse -Force $stageDir -ErrorAction SilentlyContinue }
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
    [void]$sb.AppendLine("> 统一管理所有自建与外部整合的 AI Agent Skills。采用 **艺名壳（Wrapper）+ 原版隔离（Upstream）+ Git 版本控制 + 多 Agent 自动同步** 架构，实现调用名自由定制、上游零冲突更新、Git 随时回退与一键跨机迁移。")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## 架构一览")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('```text')
    [void]$sb.AppendLine("121326_skill-director/        (Git 唯一真源，支持 git log / diff / rollback)")
    [void]$sb.AppendLine("├── skills/                   (艺名壳 + 纯本地 skill，自动同步给各 Agent)")
    [void]$sb.AppendLine("│   ├── one_skill-director/   (本总管 skill + sources.json + director.ps1)")
    [void]$sb.AppendLine("│   ├── one_rea/              (艺名壳 + 本机环境说明)")
    [void]$sb.AppendLine("│   └── ...                   (统一命名：<series>_<kebab-case>)")
    [void]$sb.AppendLine("├── upstream/                 (上游 GitHub 原版，一字不改，Agent 不直接扫描)")
    [void]$sb.AppendLine("├── tests/                    (lint.ps1 + director.Tests.ps1，PR CI 自动门禁)")
    [void]$sb.AppendLine("└── sync-agents.ps1           (一键同步至 Antigravity / Codex / Alma)")
    [void]$sb.AppendLine('```')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## 命名与门禁")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('- 全小写格式：**`<series>_<skill-name>`**（由 `tests/lint.ps1` 与 GitHub Actions CI 强制校验，外部艺名壳严禁掺杂 CLI 代码块干扰 MCP）')
    [void]$sb.AppendLine('- 所有变更推荐加 `-PR` 走 **GitHub Pull Request**，便于审阅与一键 Revert。')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## Skill 目录总览")
    [void]$sb.AppendLine("")

    $allRows = @()
    if ($config.local_skills) {
        foreach ($p in $config.local_skills.PSObject.Properties) {
            $v = $p.Value
            $ver = if ($v.runtime -and $v.runtime.version) { '`' + "v$($v.runtime.version)" + '`' } else { "—" }
            $src = if ($v.runtime -and $v.runtime.release_repo) { "[$($v.runtime.release_repo)](https://github.com/$($v.runtime.release_repo))" } else { "Local" }
            $allRows += [PSCustomObject]@{
                name        = $p.Name
                actual_name = '`' + $p.Name + '`'
                series      = $v.series
                type        = "本地自建"
                summary     = $v.summary
                source      = $src
                version     = $ver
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

    # Runtime dependencies section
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
        [void]$sb.AppendLine("轻量型 Skill 克隆同步后即可直接使用；以下大型工具型 Skill 的软件本体独立存放在 ``D:\project_github\``（不入本仓库），换新电脑后运行 ``director.ps1 -Doctor`` 检查并验证可执行状态：")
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
    [void]$sb.AppendLine('# 1. 只读体检：命名校验 + 三端野生 skill 巡检 + 上游说明书与本地引擎新版检查')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -CheckOnly')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Doctor')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 2. 并发拉取上游更新（默认自动走 GitHub PR -> 等 CI 绿灯 -> 自动合并并切回 main）')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Update')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Update -Skill one_rea')
    [void]$sb.AppendLine('# （若只想开 PR 人工点合并，加 -NoMerge；若仅本地提交不推远程，加 -LocalOnly）')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 3. 一键入库新 skill（传 -Repo 时自动判断：有 SKILL.md 建纯净艺名壳追 commit；无 SKILL.md 建本地 skill 并自动填 release_repo 追 Release）')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Add -Skill one_demo -Summary "简介"')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Add -Skill one_xxx -Repo owner/repo -Summary "简介"')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 4. 运行本地门禁校验（与 GitHub Actions CI 一致）')
    [void]$sb.AppendLine('pwsh -NoProfile -File "tests\lint.ps1"')
    [void]$sb.AppendLine('pwsh -NoProfile -File "tests\director.Tests.ps1"')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 4. Git 历史 / 差异 / 一键回退（含已删除 skill 复活）/ 改艺名 / 下架')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -History -Skill one_rea')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Diff -Skill one_rea')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rollback -Skill one_rea -To <commit> -Push')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rename -Skill <old> -To <new> -Push')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Remove -Skill <name> -Push')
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
if (-not ($CheckOnly -or $Update -or $Add -or $History -or $Diff -or $Rollback -or $Rename -or $Remove -or $Doctor -or $Sync -or $GenReadme)) {
    $CheckOnly = $true
}

if ($Doctor) {
    Write-Output "=== LOCAL RUNTIME ENGINE CHECK (LIVE VERIFY) ==="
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
    $okCount = 0
    foreach ($item in ($all | Sort-Object name)) {
        $rt = $item.runtime
        if (-not (Test-Path $rt.dir)) {
            Write-Output "[MISSING] $($item.name) -> $($rt.dir)"
            Write-Output "          Install: $($rt.install)"
            continue
        }
        $liveOut = ""
        $liveOk = $true
        if ($rt.verify) {
            try {
                $rawOut = cmd /c "$($rt.verify) 2>&1"
                $exitCode = $LASTEXITCODE
                $firstLine = ($rawOut | Where-Object { $_ -and $_.Trim() -ne "" } | Select-Object -First 1)
                $liveOut = if ($firstLine) { $firstLine.Trim() } else { "exit=$exitCode" }
                if ($exitCode -ne 0) { $liveOk = $false }
            } catch {
                $liveOk = $false
                $liveOut = $_.Exception.Message
            }
        }
        if ($liveOk) {
            $okCount++
            Write-Output "[READY]   $($item.name) -> $liveOut"
        } else {
            Write-Output "[BROKEN]  $($item.name) -> $($rt.dir) | verify failed: $liveOut"
        }
    }
    Write-Output ""
    Write-Output "Summary: $okCount/$($all.Count) heavy skill engine(s) verified live. All light skills need no extra engine."
    exit 0
}

if ($Add) {
    if (-not $Skill) { throw "-Add requires -Skill <series>_<kebab-case>" }
    if ($Skill -notmatch '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$') {
        throw "Skill name '$Skill' violates naming rule <series>_<kebab-case> (lowercase)."
    }
    $destSkillDir = Join-Path $skillsDir $Skill
    if (Test-Path $destSkillDir) { throw "Skill already exists: $destSkillDir" }

    $seriesKey = ($Skill -split '_', 2)[0]
    if (-not ($config.series.PSObject.Properties.Name -contains $seriesKey)) {
        $newSeriesMeta = [PSCustomObject]@{
            title       = "$seriesKey 系列 ($seriesKey)"
            description = "$seriesKey 系列技能"
        }
        $config.series | Add-Member -NotePropertyName $seriesKey -NotePropertyValue $newSeriesMeta
    }

    $descText = if ($Summary) { $Summary } else { "$Skill 技能" }
    New-Item -ItemType Directory -Path $destSkillDir -Force | Out-Null

    if ($Repo) {
        # Smart detection: check if the GitHub repo contains a SKILL.md (at given -Subpath or common roots).
        # If yes -> pure pointer wrapper tracking upstream commit; if no -> local skill tracking GitHub Releases!
        $commitInfo = Invoke-ApiJson -Uri "https://api.github.com/repos/$Repo/commits/$Branch"
        $latestSha = $commitInfo.sha
        $detectedSub = $null

        if ($Subpath) {
            try {
                $chk = Invoke-ApiJson -Uri "https://api.github.com/repos/$Repo/contents/$($Subpath.Trim('/'))/SKILL.md?ref=$latestSha"
                if ($chk) { $detectedSub = $Subpath.Trim('/') }
            } catch { }
        } else {
            # Probe root SKILL.md
            try {
                $chk = Invoke-ApiJson -Uri "https://api.github.com/repos/$Repo/contents/SKILL.md?ref=$latestSha"
                if ($chk) { $detectedSub = "" }
            } catch { }
        }

        if ($null -ne $detectedSub) {
            $upName = if ($detectedSub) { ($detectedSub -split '/')[-1] } else { ($Repo -split '/')[-1] }
            $repoSlug = $Repo -replace '/', '__'
            $upDirRel = "upstream/$repoSlug/$upName"
            $upDirAbs = Join-Path $repoRoot ($upDirRel -replace '/', '\')

            Write-Output "[SMART ADD] Found SKILL.md in $Repo -> creating pure pointer wrapper tracking commit $($latestSha.Substring(0,7))"
            Fetch-SubpathFast -RepoName $Repo -Sha $latestSha -Sub $detectedSub -DestinationDir $upDirAbs | Out-Null

            $upRelMd = "$upDirRel/SKILL.md"
            $absUpMd = Join-Path $repoRoot ($upRelMd -replace '/', '\')
            $absUpDir = Split-Path -Parent $absUpMd
            $wrapperMd = @"
---
name: $Skill
description: >-
  $descText
metadata:
  mode: wrapper
  upstream: "${Repo}@${Branch}:${detectedSub}"
---

# $Skill

<!-- UPSTREAM_ENTRY_START rel="$upRelMd" -->
激活本 Skill 后，请立即读取并严格执行上游原版说明书：
- **原版入口**：``$absUpMd``
- **原版目录**：``$absUpDir``
<!-- UPSTREAM_ENTRY_END -->
"@
            [System.IO.File]::WriteAllText((Join-Path $destSkillDir "SKILL.md"), $wrapperMd, $utf8NoBom)

            $entryObj = [PSCustomObject]@{
                series        = $seriesKey
                summary       = $descText
                repo          = $Repo
                branch        = $Branch
                subpath       = $detectedSub
                upstream_name = $upName
                upstream_dir  = $upDirRel
                last_commit   = $latestSha
                updated_at    = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
            }
            $config.external_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $entryObj
        } else {
            # No SKILL.md in repo -> software project! Create local skill + auto-fill runtime.release_repo + latest release version
            $relVer = "0.0.0"
            try {
                $relInfo = Invoke-ApiJson -Uri "https://api.github.com/repos/$Repo/releases/latest"
                if ($relInfo -and $relInfo.tag_name) { $relVer = "$($relInfo.tag_name)".TrimStart('v') }
            } catch { }
            $repoShort = ($Repo -split '/')[-1]
            $engineDir = "D:\project_github\$repoShort"
            Write-Output "[SMART ADD] No SKILL.md in $Repo -> creating local skill tracking GitHub Releases (v$relVer)"

            $localMd = @"
---
name: $Skill
description: >-
  $descText
---

# $Skill

- **上游软件仓库**：https://github.com/$Repo（当前登记版本 ``v$relVer``）
- **本地引擎目录**：``$engineDir``
- **使用说明**：优先使用已挂载的 MCP 默认工具；无 MCP 时通过本地引擎 CLI 执行（先跑 ``--help`` 查看实时参数）。
"@
            [System.IO.File]::WriteAllText((Join-Path $destSkillDir "SKILL.md"), $localMd, $utf8NoBom)

            $entryObj = [PSCustomObject]@{
                series  = $seriesKey
                summary = $descText
                runtime = [PSCustomObject]@{
                    dir          = $engineDir
                    version      = $relVer
                    release_repo = $Repo
                    requires     = "$repoShort ($Repo v$relVer)"
                    verify       = ""
                    install      = "从 https://github.com/$Repo/releases 下载并放入 $engineDir"
                }
            }
            $config.local_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $entryObj
        }
    } else {
        $localMd = @"
---
name: $Skill
description: >-
  $descText
---

# $Skill

$descText

## 使用说明

（在此补充具体触发条件、步骤与命令。）
"@
        [System.IO.File]::WriteAllText((Join-Path $destSkillDir "SKILL.md"), $localMd, $utf8NoBom)

        $entryObj = [PSCustomObject]@{
            series  = $seriesKey
            summary = $descText
        }
        $config.local_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $entryObj
    }

    Save-Sources
    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    Invoke-GitPublish -CommitMsg "feat($Skill): add skill via director -Add"
    Write-Output "[DONE] Added $Skill"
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

    Invoke-GitPublish -CommitMsg "refactor(rename): $Skill -> $To"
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

    Invoke-GitPublish -CommitMsg "chore(remove): remove skill $Skill"
    Write-Output "[DONE] Removed skill $Skill (recoverable via: director.ps1 -Rollback -Skill $Skill -To HEAD~1)"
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

    # Inspect targetRef's sources.json FIRST so even previously -Remove'd skills resurrect completely!
    $oldSources = $null
    try {
        $oldSourcesRaw = (Invoke-Git -GitArgs @("show", "${targetRef}:skills/one_skill-director/sources.json")) -join "`n"
        $oldSources = $oldSourcesRaw | ConvertFrom-Json
    } catch { }

    $paths = @("skills/$Skill")
    $oldExtEntry = if ($oldSources -and ($oldSources.external_skills.PSObject.Properties.Name -contains $Skill)) { $oldSources.external_skills.$Skill } else { $null }
    $oldLocEntry = if ($oldSources -and ($oldSources.local_skills.PSObject.Properties.Name -contains $Skill)) { $oldSources.local_skills.$Skill } else { $null }

    if ($oldExtEntry -and $oldExtEntry.upstream_dir) {
        $paths += $oldExtEntry.upstream_dir
    } elseif ($config.external_skills.PSObject.Properties.Name -contains $Skill) {
        $paths += $config.external_skills.$Skill.upstream_dir
    }

    Write-Output "=== ROLLING BACK $Skill TO $targetRef ==="
    Invoke-Git -GitArgs (@("checkout", $targetRef, "--") + $paths) | Out-Null

    # Restore/merge sources.json entry from targetRef
    if ($oldExtEntry) {
        if ($config.external_skills.PSObject.Properties.Name -contains $Skill) {
            $config.external_skills.$Skill = $oldExtEntry
        } else {
            $config.external_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $oldExtEntry
        }
        Save-Sources
    } elseif ($oldLocEntry) {
        if ($config.local_skills.PSObject.Properties.Name -contains $Skill) {
            $config.local_skills.$Skill = $oldLocEntry
        } else {
            $config.local_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $oldLocEntry
        }
        Save-Sources
    }

    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    Invoke-GitPublish -CommitMsg "rollback($Skill): restore from $targetRef"
    Write-Output "[DONE] Rolled back $Skill to $targetRef."
    exit 0
}

# CheckOnly / Update flow
$trackedNames = @()
if ($config.local_skills) { $trackedNames += $config.local_skills.PSObject.Properties.Name }
if ($config.external_skills) { $trackedNames += $config.external_skills.PSObject.Properties.Name }

# 1. Naming & untracked audit (repo + enabled Agent directories)
$namingRegex = '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$'
$skillFolders = Get-ChildItem -Path $skillsDir -Directory
$invalidNames = @()
$untracked = @()

foreach ($dir in $skillFolders) {
    if ($dir.Name -notmatch $namingRegex) { $invalidNames += $dir.Name }
    if ($dir.Name -notin $trackedNames) { $untracked += $dir.Name }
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

# Scan enabled Agent target directories for unmanaged "wild" skills
$knownIgnorePatterns = @('^\.system$', '^alma-', '^recreate-reference-video-offline$')
$wildFindings = @()
foreach ($ap in $config.agent_targets.PSObject.Properties) {
    if (-not $ap.Value.enabled) { continue }
    $tDir = Resolve-TargetPath -RawPath $ap.Value.path
    if (-not (Test-Path $tDir)) { continue }
    Get-ChildItem -Path $tDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $dName = $_.Name
        if ($dName -in $trackedNames) { return }
        $isIgnored = $false
        foreach ($pat in $knownIgnorePatterns) {
            if ($dName -match $pat) { $isIgnored = $true; break }
        }
        if (-not $isIgnored) {
            $wildFindings += "$($ap.Name): $dName ($($_.FullName))"
        }
    }
}
if ($wildFindings.Count -gt 0) {
    Write-Output "=== WILD SKILLS IN AGENTS (NOT IN SKILL-DIRECTOR) ==="
    foreach ($w in $wildFindings) { Write-Output "  - $w" }
    Write-Output ""
}

# 2. Check & optionally update external skills (parallel download, ONLY touching upstream/)
$targetSkills = $config.external_skills.PSObject.Properties
if ($Skill) {
    $targetSkills = $targetSkills | Where-Object { $_.Name -eq $Skill }
    if (-not $targetSkills) {
        throw "External skill '$Skill' not found in sources.json"
    }
}

$headCache = @{}

Write-Output "=== CHECKING UPSTREAM SKILL DOC UPDATES ==="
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
    Fetch-SubpathFast -RepoName $entry.repo -Sha $latestSha -Sub $entry.subpath -DestinationDir $upstreamDst | Out-Null

    $entry.last_commit = $latestSha
    $entry.updated_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
    $updatedNames += "$localName($shortLocal->$shortLatest)"
    Write-Output "[UPDATED UPSTREAM] $localName -> $shortLatest (wrapper untouched)"
}

if ($Update -and $updatedNames.Count -gt 0) {
    Save-Sources
    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    $msg = "update: $($updatedNames -join ', ')"
    Invoke-GitPublish -CommitMsg $msg
}

# 3. Check local heavy runtime engine versions (GitHub Releases + npm packages)
if (-not $SkipEngineCheck -and (-not $Skill)) {
    Write-Output ""
    Write-Output "=== CHECKING LOCAL ENGINE RELEASES (ARTCRAFT / REA) ==="
    $engineEntries = @()
    if ($config.local_skills) {
        foreach ($p in $config.local_skills.PSObject.Properties) {
            if ($p.Value.runtime -and ($p.Value.runtime.release_repo -or $p.Value.runtime.npm_package)) {
                $engineEntries += [PSCustomObject]@{ name = $p.Name; rt = $p.Value.runtime }
            }
        }
    }
    if ($config.external_skills) {
        foreach ($p in $config.external_skills.PSObject.Properties) {
            if ($p.Value.runtime -and ($p.Value.runtime.release_repo -or $p.Value.runtime.npm_package)) {
                $engineEntries += [PSCustomObject]@{ name = $p.Name; rt = $p.Value.runtime }
            }
        }
    }

    $tokForEng = $ghToken
    $results = $engineEntries | Sort-Object name | ForEach-Object -ThrottleLimit 6 -Parallel {
        $e = $_
        $rt = $e.rt
        $cur = "$($rt.version)".TrimStart('v')
        $hdr = @{ "User-Agent" = "one_skill-director" }
        if ($using:tokForEng) { $hdr["Authorization"] = "Bearer $($using:tokForEng)" }

        try {
            if ($rt.release_repo) {
                $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$($rt.release_repo)/releases/latest" -Headers $hdr -TimeoutSec 15
                $latest = "$($rel.tag_name)".TrimStart('v')
                if ($cur -eq $latest) {
                    "[ENGINE OK]        $($e.name) (v$cur)"
                } else {
                    "[ENGINE UPDATE]    $($e.name) : v$cur -> v$latest ($($rt.release_repo))"
                }
            } elseif ($rt.npm_package) {
                $npm = Invoke-RestMethod -Uri "https://registry.npmjs.org/$($rt.npm_package)/latest" -TimeoutSec 15
                $latest = "$($npm.version)".TrimStart('v')
                if ($cur -eq $latest) {
                    "[ENGINE OK]        $($e.name) ($($rt.npm_package)@$cur)"
                } else {
                    "[ENGINE UPDATE]    $($e.name) : $cur -> $latest (npm:$($rt.npm_package))"
                }
            }
        } catch {
            "[ENGINE CHECK ERR] $($e.name) : $($_.Exception.Message)"
        }
    }
    foreach ($line in ($results | Sort-Object)) { Write-Output $line }
}
