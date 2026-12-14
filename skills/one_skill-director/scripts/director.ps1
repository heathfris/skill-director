#Requires -Version 7.0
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
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom
$pwshExe = (Get-Process -Id $PID).Path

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

function Write-Utf8Lf {
    param([string]$Path, [string]$Content)
    $normalized = ($Content -replace "`r`n", "`n" -replace "`r", "`n")
    if (-not $normalized.EndsWith("`n")) { $normalized += "`n" }
    [System.IO.File]::WriteAllText($Path, $normalized, $utf8NoBom)
}

function Get-PropNames {
    param($Obj)
    if ($null -eq $Obj) { return @() }
    return @($Obj.PSObject.Properties | ForEach-Object Name)
}

$config = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
foreach ($sec in @("series", "agent_targets", "local_skills", "external_skills")) {
    if ($null -eq $config.$sec) {
        $config | Add-Member -NotePropertyName $sec -NotePropertyValue ([PSCustomObject]@{}) -Force
    }
}

$headers = @{ "User-Agent" = "one_skill-director" }
$ghToken = ""
$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if ($ghCmd) {
    try {
        $tok = (& $ghCmd.Source auth token 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 0 -and $tok) {
            $ghToken = $tok
            $headers["Authorization"] = "Bearer $ghToken"
        }
    } catch { }
}

function Resolve-GitExe {
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    if ($config.git_exe -and (Test-Path $config.git_exe)) { return $config.git_exe }
    foreach ($p in @(
        "C:\Program Files\Git\cmd\git.exe",
        "C:\Program Files (x86)\Git\cmd\git.exe",
        "F:\Backend\Git\Git\cmd\git.exe"
    )) {
        if (Test-Path $p) { return $p }
    }
    throw "未找到 git.exe：请先安装 Git 并加入 PATH。"
}

function Invoke-Git {
    param([string[]]$GitArgs)
    $git = Resolve-GitExe
    $output = & $git -C $repoRoot @GitArgs 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) {
        throw "git $($GitArgs -join ' ') failed (exit $LASTEXITCODE): $($output -join "`n")"
    }
    return $output
}

function Invoke-GitStdout {
    param([string[]]$GitArgs)
    $git = Resolve-GitExe
    $output = & $git -C $repoRoot @GitArgs 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw "git $($GitArgs -join ' ') failed (exit $LASTEXITCODE)"
    }
    return $output
}

function Get-DefaultBranch {
    try {
        $sym = (Invoke-GitStdout -GitArgs @("symbolic-ref", "--short", "refs/remotes/origin/HEAD") | Out-String).Trim()
        if ($sym -match '^origin/(.+)$') { return $Matches[1] }
    } catch { }
    $git = Resolve-GitExe
    & $git -C $repoRoot show-ref --verify --quiet refs/heads/main 2>$null
    if ($LASTEXITCODE -eq 0) { return "main" }
    & $git -C $repoRoot show-ref --verify --quiet refs/heads/master 2>$null
    if ($LASTEXITCODE -eq 0) { return "master" }
    return "main"
}

function Assert-CleanWorkTree {
    if ($NoCommit) { return }
    $dirty = Invoke-GitStdout -GitArgs @("status", "--porcelain")
    if ($dirty) {
        throw "Working tree has uncommitted changes; commit/stash them first or pass -NoCommit:`n$($dirty -join "`n")"
    }
    $curBranch = (Invoke-GitStdout -GitArgs @("rev-parse", "--abbrev-ref", "HEAD") | Out-String).Trim()
    if (-not $curBranch -or $curBranch -eq "HEAD") {
        throw "Detached HEAD is not supported for publishing; checkout a branch first or pass -NoCommit."
    }
    if (-not $LocalOnly) {
        $baseBranch = Get-DefaultBranch
        if ($curBranch -ne $baseBranch) {
            throw "Refusing to auto-PR from non-base branch '$curBranch' (expected '$baseBranch'). Switch to '$baseBranch' or pass -LocalOnly / -NoCommit."
        }
        if (-not $ghCmd) {
            throw "gh CLI not found; install/authenticate gh or re-run with -LocalOnly."
        }
    }
}

function Invoke-WithRetry {
    param(
        [scriptblock]$Action,
        [string]$Label,
        [int]$MaxAttempts = 2,
        [int]$DelaySeconds = 3
    )
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            return (& $Action)
        } catch {
            if ($attempt -eq $MaxAttempts) { throw }
            Write-Warning "$Label failed (attempt $attempt/$MaxAttempts): $($_.Exception.Message). Retrying in ${DelaySeconds}s..."
            Start-Sleep -Seconds $DelaySeconds
        }
    }
}

function Invoke-GitPublish {
    param([string]$CommitMsg = "chore(skills): automated skill-director update")
    if ($NoCommit) { return }

    # Always run local lint gate before committing/publishing
    $lintFile = [System.IO.Path]::Combine($repoRoot, "tests", "lint.ps1")
    if (Test-Path $lintFile) {
        $lintOut = & $pwshExe -NoProfile -File $lintFile -RepoRoot $repoRoot 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) {
            throw "Local lint failed before commit:`n$($lintOut -join "`n")"
        }
    }

    Invoke-Git -GitArgs @("add", "-A") | Out-Null
    $status = Invoke-GitStdout -GitArgs @("status", "--porcelain")
    if (-not $status) {
        Write-Output "No changes to commit."
        return
    }

    $origBranch = (Invoke-GitStdout -GitArgs @("rev-parse", "--abbrev-ref", "HEAD") | Out-String).Trim()
    if (-not $origBranch -or $origBranch -eq "HEAD") {
        throw "Detached HEAD is not supported for publishing; checkout a branch first or pass -NoCommit."
    }

    # LocalOnly mode (used by tests or offline edits): commit directly on current branch without remote PR
    if ($LocalOnly) {
        Invoke-Git -GitArgs @("commit", "-m", $CommitMsg) | ForEach-Object { Write-Output $_ }
        if ($Push) {
            Invoke-WithRetry -Label "git push" -Action {
                Invoke-Git -GitArgs @("push", "origin", "HEAD") | ForEach-Object { Write-Output $_ }
            }
        }
        return
    }

    # Default workflow: branch -> commit -> push -> GitHub PR -> wait CI -> auto-merge -> return to base branch
    $baseBranch = Get-DefaultBranch
    if ($origBranch -ne $baseBranch) {
        throw "Refusing to auto-PR from non-base branch '$origBranch' (expected '$baseBranch'). Switch to '$baseBranch' or pass -LocalOnly / -NoCommit."
    }
    if (-not $ghCmd) {
        throw "gh CLI not found; install/authenticate gh or re-run with -LocalOnly."
    }

    $workBranch = "chore/director-" + (Get-Date -Format "yyyyMMdd-HHmmss")
    Invoke-Git -GitArgs @("checkout", "-b", $workBranch) | Out-Null
    $committed = $false
    $merged = $false

    try {
        Invoke-Git -GitArgs @("commit", "-m", $CommitMsg) | ForEach-Object { Write-Output $_ }
        $committed = $true

        Write-Output "=== PUSHING BRANCH $workBranch & OPENING GITHUB PR ==="
        Invoke-WithRetry -Label "git push $workBranch" -Action {
            Invoke-Git -GitArgs @("push", "-u", "origin", $workBranch) | ForEach-Object { Write-Output $_ }
        }

        Push-Location $repoRoot
        try {
            $prUrl = Invoke-WithRetry -Label "gh pr create" -Action {
                $out = (& $ghCmd.Source pr create --base $baseBranch --head $workBranch --title $CommitMsg --body "Automated PR created by ``one_skill-director``. Verified by local lint and GitHub Actions CI. One-click Revert available on GitHub." 2>&1 | Out-String).Trim()
                if ($LASTEXITCODE -ne 0) {
                    throw "gh pr create failed (exit $LASTEXITCODE): $out"
                }
                return $out
            }
            Write-Output "[PR CREATED] $prUrl"

            if ($NoMerge) {
                Write-Output "[INFO] -NoMerge specified; PR left open ($prUrl) on branch '$workBranch'."
                return
            }

            Write-Output "=== WAITING FOR GITHUB ACTIONS CI ==="
            $checksReady = $false
            for ($i = 0; $i -lt 10; $i++) {
                $probe = (& $ghCmd.Source pr checks $workBranch 2>&1 | Out-String)
                if ($LASTEXITCODE -eq 0 -or $probe -notmatch "no checks reported") {
                    $checksReady = $true
                    break
                }
                Start-Sleep -Seconds 3
            }
            if (-not $checksReady) {
                Write-Warning "No GitHub Actions checks reported after 30s; proceeding to watch once."
            }

            & $ghCmd.Source pr checks $workBranch --watch --interval 5
            if ($LASTEXITCODE -ne 0) {
                throw "GitHub Actions CI failed on PR ($prUrl); merge aborted so $baseBranch stays clean."
            }

            Write-Output "=== CI PASSED: AUTO-MERGING PR & SYNCING $baseBranch ==="
            Invoke-WithRetry -Label "gh pr merge" -Action {
                & $ghCmd.Source pr merge $workBranch --merge --delete-branch
                if ($LASTEXITCODE -ne 0) {
                    throw "gh pr merge failed (exit $LASTEXITCODE) for PR ($prUrl)"
                }
            }
            $merged = $true
        } finally {
            Pop-Location
        }

        $curBranch = (Invoke-GitStdout -GitArgs @("rev-parse", "--abbrev-ref", "HEAD") | Out-String).Trim()
        if ($curBranch -ne $baseBranch) {
            Invoke-Git -GitArgs @("checkout", $baseBranch) | Out-Null
        }
        Invoke-WithRetry -Label "git pull $baseBranch" -Action {
            Invoke-Git -GitArgs @("pull", "--ff-only", "origin", $baseBranch) | Out-Null
        }
        Write-Output "[MERGED] $prUrl -> $baseBranch (revert anytime on GitHub)"
    } finally {
        if (-not $merged) {
            try {
                $curBranch = (Invoke-GitStdout -GitArgs @("rev-parse", "--abbrev-ref", "HEAD") | Out-String).Trim()
                if ($curBranch -eq $workBranch) {
                    Invoke-Git -GitArgs @("checkout", $baseBranch) | Out-Null
                    if (-not $committed) {
                        Invoke-Git -GitArgs @("branch", "-D", $workBranch) | Out-Null
                    } else {
                        Write-Output "[INFO] Switched working tree back to '$baseBranch' (branch '$workBranch' preserved)."
                    }
                }
            } catch {
                Write-Warning "Could not switch back to '$baseBranch': $($_.Exception.Message)"
            }
        }
    }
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
        $expanded = Join-Path $HOME ($Matches[1] -replace '[/\\]', [System.IO.Path]::DirectorySeparatorChar)
    }
    return [Environment]::ExpandEnvironmentVariables($expanded)
}

function Format-GitHubPath {
    param([string]$Path)
    if (-not $Path) { return "" }
    return (($Path.Trim('/') -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
}

function Collect-ContentsFiles {
    param(
        [string]$RepoName,
        [string]$Sha,
        [string]$Sub,
        [string]$RelBase = ""
    )
    $cleanSub = $Sub.Trim('/')
    $encSub = Format-GitHubPath -Path $cleanSub
    $apiUrl = if ($encSub) {
        "https://api.github.com/repos/$RepoName/contents/${encSub}?ref=$Sha"
    } else {
        "https://api.github.com/repos/$RepoName/contents?ref=$Sha"
    }
    $items = Invoke-ApiJson -Uri $apiUrl
    if ($items -isnot [System.Array]) { $items = @($items) }

    $list = @()
    foreach ($item in $items) {
        $rel = if ($RelBase) { "$RelBase/$($item.name)" } else { $item.name }
        if ($item.type -eq "file" -and $item.download_url) {
            $list += [PSCustomObject]@{
                path = $item.path
                rel  = $rel
            }
        } elseif ($item.type -eq "dir") {
            $list += Collect-ContentsFiles -RepoName $RepoName -Sha $Sha -Sub $item.path -RelBase $rel
        }
    }
    return $list
}

function Get-RepoTreeBlobs {
    param(
        [string]$RepoName,
        [string]$Sha
    )
    $treeResp = Invoke-ApiJson -Uri "https://api.github.com/repos/$RepoName/git/trees/${Sha}?recursive=1"
    $blobs = @()
    if ($treeResp -and $treeResp.tree) {
        $blobs = @($treeResp.tree | Where-Object { $_.type -eq "blob" })
    }
    return [PSCustomObject]@{
        truncated = [bool]($treeResp -and $treeResp.truncated)
        blobs     = $blobs
    }
}

function Fetch-SubpathFast {
    param(
        [string]$RepoName,
        [string]$Sha,
        [string]$Sub,
        [string]$DestinationDir
    )
    $cleanSub = if ($Sub) { $Sub.Trim('/') } else { "" }
    $files = @()
    $treeInfo = Get-RepoTreeBlobs -RepoName $RepoName -Sha $Sha
    if ($treeInfo.truncated) {
        $files = @(Collect-ContentsFiles -RepoName $RepoName -Sha $Sha -Sub $cleanSub)
    } else {
        $prefix = if ($cleanSub) { "$cleanSub/" } else { "" }
        foreach ($b in $treeInfo.blobs) {
            if ($prefix -eq "") {
                $files += [PSCustomObject]@{ path = $b.path; rel = $b.path }
            } elseif ($b.path.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $files += [PSCustomObject]@{ path = $b.path; rel = $b.path.Substring($prefix.Length) }
            }
        }
    }

    if ($files.Count -eq 0) {
        throw "No files found under '$cleanSub' in $RepoName@$Sha"
    }

    $parentOfDst = Split-Path -Parent $DestinationDir
    New-Item -ItemType Directory -Path $parentOfDst -Force | Out-Null
    $stageDir = Join-Path $parentOfDst (".stage_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    try {
        # Pre-create directories so parallel workers never race on mkdir
        foreach ($f in $files) {
            $parent = Split-Path -Parent (Join-Path $stageDir ($f.rel -replace '/', [System.IO.Path]::DirectorySeparatorChar))
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        }

        $tokCopy = $ghToken
        $curlBin = if ($IsWindows) { "curl.exe" } else { "curl" }
        $errors = @($files | ForEach-Object -ThrottleLimit 8 -Parallel {
            $ErrorActionPreference = "Stop"
            $f = $_
            try {
                $dstFile = Join-Path $using:stageDir ($f.rel -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                $encPath = (($f.path.Trim('/') -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
                $curlArgs = @("-fsSL", "--retry", "2", "--retry-max-time", "20", "--connect-timeout", "15", "--max-time", "45")
                if ($using:tokCopy) {
                    $fileUrl = "https://api.github.com/repos/$($using:RepoName)/contents/${encPath}?ref=$($using:Sha)"
                    $curlArgs += @("-H", "Authorization: Bearer $($using:tokCopy)", "-H", "Accept: application/vnd.github.raw", "-H", "User-Agent: one_skill-director", "-o", $dstFile, $fileUrl)
                } else {
                    $fileUrl = "https://raw.githubusercontent.com/$($using:RepoName)/$($using:Sha)/$encPath"
                    $curlArgs += @("-o", $dstFile, $fileUrl)
                }
                & $using:curlBin @curlArgs 2>$null
                if ($LASTEXITCODE -ne 0) {
                    "curl failed ($LASTEXITCODE) for $($f.path)"
                }
            } catch {
                "download exception for $($f.path): $($_.Exception.Message)"
            }
        } | Where-Object { $_ })

        if ($errors.Count -gt 0) {
            throw "Parallel download error(s): $($errors -join '; ')"
        }

        # Atomic same-volume swap with rollback on failure
        $backupDir = $null
        try {
            if (Test-Path -LiteralPath $DestinationDir) {
                $backupDir = Join-Path $parentOfDst (".bak_" + [guid]::NewGuid().ToString("N"))
                Move-Item -LiteralPath $DestinationDir -Destination $backupDir
            }
            Move-Item -LiteralPath $stageDir -Destination $DestinationDir
            if ($backupDir -and (Test-Path -LiteralPath $backupDir)) {
                Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch {
            if ($backupDir -and (Test-Path -LiteralPath $backupDir) -and -not (Test-Path -LiteralPath $DestinationDir)) {
                Move-Item -LiteralPath $backupDir -Destination $DestinationDir -ErrorAction SilentlyContinue
            }
            throw
        }
        return $true
    } finally {
        if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Build-CodexMeta {
    $count = 0
    $entries = @()
    foreach ($p in $config.local_skills.PSObject.Properties) {
        $entries += [PSCustomObject]@{ name = $p.Name; summary = $p.Value.summary }
    }
    foreach ($p in $config.external_skills.PSObject.Properties) {
        $entries += [PSCustomObject]@{ name = $p.Name; summary = $p.Value.summary }
    }
    foreach ($e in $entries) {
        $skillDir = Join-Path $skillsDir $e.name
        if (-not (Test-Path $skillDir)) { continue }
        $agentsDir = Join-Path $skillDir "agents"
        New-Item -ItemType Directory -Path $agentsDir -Force | Out-Null
        $flatSummary = (("$($e.summary)" -replace '[\r\n\t]+', ' ').Trim())
        $escapedSummary = ($flatSummary -replace '\\', '\\' -replace '"', '\"')
        $yaml = "interface:`n  display_name: `"$($e.name)`"`n  short_description: `"$escapedSummary`"`n"
        Write-Utf8Lf -Path (Join-Path $agentsDir "openai.yaml") -Content $yaml
        $count++
    }
    Write-Output "[CODEX] Generated agents/openai.yaml for $count skill(s) (Style A: exact invoke name + concise summary)"
}

function Save-Sources {
    $jsonOut = $config | ConvertTo-Json -Depth 10
    Write-Utf8Lf -Path $sourcesPath -Content $jsonOut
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
    [void]$sb.AppendLine('- 所有变更默认自动走 **GitHub Pull Request → CI 绿灯 → 自动合并回 `main`**（人工点合并加 `-NoMerge`，仅本地提交加 `-LocalOnly`），便于审阅与一键 Revert。')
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
            $repoUrl = if ($v.subpath) { "https://github.com/$($v.repo)/tree/$($v.branch)/$($v.subpath)" } else { "https://github.com/$($v.repo)/tree/$($v.branch)" }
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
            $summaryClean = (("$($r.summary)" -replace '[\r\n]+', ' ').Trim() -replace '\|', '\|')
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
            $reqClean = (("$($rt.requires)" -replace '[\r\n]+', ' ').Trim() -replace '\|', '\|')
            $verClean = (("$($rt.verify)" -replace '[\r\n]+', ' ').Trim() -replace '\|', '\|')
            $dirClean = (("$($rt.dir)" -replace '[\r\n]+', ' ').Trim() -replace '\|', '\|')
            [void]$sb.AppendLine("| ``$($h.name)`` | ``$dirClean`` | $reqClean | ``$verClean`` |")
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
    [void]$sb.AppendLine('# 5. Git 历史 / 差异 / 一键回退（含已删除 skill 复活）/ 改艺名 / 下架')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -History -Skill one_rea')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Diff -Skill one_rea')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rollback -Skill one_rea -To <commit>')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Rename -Skill <old> -To <new>')
    [void]$sb.AppendLine('pwsh -NoProfile -File "skills\one_skill-director\scripts\director.ps1" -Remove -Skill <name>')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# 6. 新电脑迁移 / 重新同步所有本机 Agent')
    [void]$sb.AppendLine('pwsh -NoProfile -File "sync-agents.ps1"')
    [void]$sb.AppendLine('```')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("---")
    [void]$sb.AppendLine('*Auto-generated by `one_skill-director` on ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz') + '*')

    Write-Utf8Lf -Path $readmePath -Content $sb.ToString()
    Write-Output "[README] Regenerated $readmePath"
}

function Invoke-SyncAgents {
    if ($NoSync) { return }
    & $pwshExe -NoProfile -File $syncScript
    if ($LASTEXITCODE -ne 0) {
        throw "sync-agents.ps1 exited with code $LASTEXITCODE"
    }
}

# Reject conflicting action flags upfront; default to -CheckOnly if none supplied
$selectedActions = @()
foreach ($pair in @(
    @{ name = "-CheckOnly"; val = $CheckOnly.IsPresent },
    @{ name = "-Update";    val = $Update.IsPresent },
    @{ name = "-Add";       val = $Add.IsPresent },
    @{ name = "-History";   val = $History.IsPresent },
    @{ name = "-Diff";      val = $Diff.IsPresent },
    @{ name = "-Rollback";  val = $Rollback.IsPresent },
    @{ name = "-Rename";    val = $Rename.IsPresent },
    @{ name = "-Remove";    val = $Remove.IsPresent },
    @{ name = "-Doctor";    val = $Doctor.IsPresent },
    @{ name = "-Sync";      val = $Sync.IsPresent },
    @{ name = "-GenReadme"; val = $GenReadme.IsPresent }
)) {
    if ($pair.val) { $selectedActions += $pair.name }
}
if ($selectedActions.Count -gt 1) {
    throw "Conflicting action flags: $($selectedActions -join ', '). Specify only one action at a time."
}
if ($selectedActions.Count -eq 0) {
    $CheckOnly = $true
}

if ($Doctor) {
    if ($IsWindows) {
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $merged = [System.Collections.Generic.List[string]]::new()
        $sources = @(
            ($env:PATH -split ';'),
            (([Environment]::GetEnvironmentVariable("Path", "Machine")) -split ';'),
            (([Environment]::GetEnvironmentVariable("Path", "User")) -split ';')
        )
        foreach ($segList in $sources) {
            foreach ($seg in $segList) {
                $clean = if ($seg) { $seg.Trim() } else { "" }
                if ($clean -and $seen.Add($clean.TrimEnd('\'))) { [void]$merged.Add($clean) }
            }
        }
        $env:PATH = $merged -join ";"
    }

    Write-Output "=== LOCAL RUNTIME ENGINE CHECK (LIVE VERIFY) ==="
    $all = @()
    foreach ($p in $config.local_skills.PSObject.Properties) {
        if ($p.Value.runtime) { $all += [PSCustomObject]@{ name = $p.Name; runtime = $p.Value.runtime } }
    }
    foreach ($p in $config.external_skills.PSObject.Properties) {
        if ($p.Value.runtime) { $all += [PSCustomObject]@{ name = $p.Name; runtime = $p.Value.runtime } }
    }
    if ($Skill) {
        $all = @($all | Where-Object { $_.name -eq $Skill })
        if ($all.Count -eq 0) {
            $known = @((Get-PropNames $config.local_skills) + (Get-PropNames $config.external_skills))
            if ($Skill -in $known) {
                Write-Output "[LIGHT]   $Skill has no local runtime engine requirement."
                exit 0
            }
            throw "Skill '$Skill' not found in sources.json"
        }
    }

    $okCount = 0
    $failCount = 0
    $unverifiedCount = 0
    foreach ($item in ($all | Sort-Object name)) {
        $rt = $item.runtime
        $resolvedDir = if ($rt.dir) { Resolve-TargetPath -RawPath $rt.dir } else { "" }
        if ($resolvedDir -and -not (Test-Path -LiteralPath $resolvedDir)) {
            $failCount++
            Write-Output "[MISSING] $($item.name) -> $resolvedDir"
            Write-Output "          Install: $($rt.install)"
            continue
        }
        if (-not $rt.verify -or -not "$($rt.verify)".Trim()) {
            $unverifiedCount++
            Write-Output "[UNVERIFIED] $($item.name) -> $resolvedDir (no verify command configured)"
            continue
        }

        $liveOut = ""
        $liveOk = $true
        try {
            $prevEap = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            try {
                if ($IsWindows) {
                    $rawOut = & cmd /c $rt.verify 2>&1 | ForEach-Object { "$_" }
                } else {
                    $rawOut = & sh -c $rt.verify 2>&1 | ForEach-Object { "$_" }
                }
                $exitCode = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $prevEap
            }
            $firstLine = ($rawOut | Where-Object { $_ -and $_.Trim() -ne "" } | Select-Object -First 1)
            $liveOut = if ($firstLine) { $firstLine.Trim() } else { "exit=$exitCode" }
            if ($exitCode -ne 0) { $liveOk = $false }
        } catch {
            $liveOk = $false
            $liveOut = $_.Exception.Message
        }

        if ($liveOk) {
            $okCount++
            Write-Output "[READY]   $($item.name) -> $liveOut"
        } else {
            $failCount++
            Write-Output "[BROKEN]  $($item.name) -> $resolvedDir | verify failed: $liveOut"
        }
    }
    Write-Output ""
    Write-Output "Summary: $okCount/$($all.Count) verified live, $unverifiedCount unverified, $failCount missing/broken. All light skills need no extra engine."
    if ($failCount -gt 0) { exit 1 }
    exit 0
}

if ($Add) {
    if (-not $Skill) { throw "-Add requires -Skill <series>_<kebab-case>" }
    if ($Skill -notmatch '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$') {
        throw "Skill name '$Skill' violates naming rule <series>_<kebab-case> (lowercase)."
    }
    $existingTracked = @((Get-PropNames $config.local_skills) + (Get-PropNames $config.external_skills))
    if ($Skill -in $existingTracked) {
        throw "Skill '$Skill' is already registered in sources.json."
    }
    $destSkillDir = Join-Path $skillsDir $Skill
    if (Test-Path -LiteralPath $destSkillDir) { throw "Skill already exists: $destSkillDir" }

    $descText = if ($Summary) { ($Summary -replace '[\r\n\t]+', ' ').Trim() } else { "$Skill 技能" }
    if ($descText.Length -lt 4) {
        throw "-Summary must be at least 4 characters (got '$descText')."
    }

    Assert-CleanWorkTree

    $seriesKey = ($Skill -split '_', 2)[0]
    $skillSlug = ($Skill -split '_', 2)[1]
    $createdSkillDir = $false
    $createdUpDir = $null

    try {
        if ($Repo) {
            if (-not $PSBoundParameters.ContainsKey("Branch")) {
                try {
                    $repoMeta = Invoke-ApiJson -Uri "https://api.github.com/repos/$Repo"
                    if ($repoMeta -and $repoMeta.default_branch) { $Branch = $repoMeta.default_branch }
                } catch { }
            }
            $commitInfo = Invoke-ApiJson -Uri "https://api.github.com/repos/$Repo/commits/$Branch"
            if (-not $commitInfo -or -not $commitInfo.sha) {
                throw "Failed to resolve HEAD commit for ${Repo}@${Branch}"
            }
            $latestSha = $commitInfo.sha
            $detectedSub = $null

            if ($Subpath) {
                $cleanSub = $Subpath.Trim('/')
                $encSub = Format-GitHubPath -Path $cleanSub
                $chk = Invoke-ApiJson -Uri "https://api.github.com/repos/$Repo/contents/${encSub}/SKILL.md?ref=$latestSha"
                if (-not $chk) {
                    throw "SKILL.md not found at '$cleanSub/SKILL.md' in ${Repo}@${Branch}"
                }
                $detectedSub = $cleanSub
            } else {
                $treeInfo = Get-RepoTreeBlobs -RepoName $Repo -Sha $latestSha
                if ($treeInfo.truncated) {
                    Write-Warning "Repository tree for ${Repo}@${Branch} was truncated by GitHub; if SKILL.md is deeply nested, re-run with -Subpath <dir>."
                }
                $skillMdBlobs = @($treeInfo.blobs | Where-Object { $_.path -eq "SKILL.md" -or $_.path -like "*/SKILL.md" } | Select-Object -ExpandProperty path)
                if ($skillMdBlobs -contains "SKILL.md") {
                    $detectedSub = ""
                } elseif ($skillMdBlobs.Count -eq 1) {
                    $detectedSub = ($skillMdBlobs[0] -replace '/SKILL\.md$', '')
                } elseif ($skillMdBlobs.Count -gt 1) {
                    $slugMatch = @($skillMdBlobs | Where-Object { (($_ -replace '/SKILL\.md$', '') -split '/')[-1] -ieq $skillSlug })
                    if ($slugMatch.Count -eq 1) {
                        $detectedSub = ($slugMatch[0] -replace '/SKILL\.md$', '')
                    } else {
                        $candList = ($skillMdBlobs | ForEach-Object { $_ -replace '/SKILL\.md$', '' }) -join ', '
                        throw "Multiple SKILL.md files found in ${Repo}@${Branch} ($candList). Re-run with -Subpath <dir>."
                    }
                }
            }

            if ($null -ne $detectedSub) {
                $upName = if ($detectedSub) { ($detectedSub -split '/')[-1] } else { ($Repo -split '/')[-1] }
                $repoSlug = $Repo -replace '/', '__'
                $upDirRel = "upstream/$repoSlug/$upName"

                # Avoid leaf-name collision with another skill from the same repo
                $collision = $false
                foreach ($ep in $config.external_skills.PSObject.Properties) {
                    if ($ep.Value.upstream_dir -eq $upDirRel -and $ep.Value.subpath -ne $detectedSub) {
                        $collision = $true
                        break
                    }
                }
                if ($collision -and $detectedSub) {
                    $safeSubSlug = ($detectedSub -replace '[^a-zA-Z0-9._-]+', '__').Trim('_')
                    $upDirRel = "upstream/$repoSlug/$safeSubSlug"
                }

                $upDirAbs = Join-Path $repoRoot ($upDirRel -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                Write-Output "[SMART ADD] Found SKILL.md in $Repo (subpath='$detectedSub') -> creating pure pointer wrapper tracking commit $($latestSha.Substring(0,7))"
                Fetch-SubpathFast -RepoName $Repo -Sha $latestSha -Sub $detectedSub -DestinationDir $upDirAbs | Out-Null
                $createdUpDir = $upDirAbs

                New-Item -ItemType Directory -Path $destSkillDir -Force | Out-Null
                $createdSkillDir = $true

                $upRelMd = "$upDirRel/SKILL.md"
                $absUpMd = Join-Path $repoRoot ($upRelMd -replace '/', [System.IO.Path]::DirectorySeparatorChar)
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
                Write-Utf8Lf -Path (Join-Path $destSkillDir "SKILL.md") -Content $wrapperMd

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
                    if ($relInfo -and $relInfo.tag_name) { $relVer = ("$($relInfo.tag_name)" -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '') }
                } catch { }
                $repoShort = ($Repo -split '/')[-1]
                $engineDir = "D:\project_github\$repoShort"
                Write-Output "[SMART ADD] No SKILL.md in $Repo -> creating local skill tracking GitHub Releases (v$relVer)"

                New-Item -ItemType Directory -Path $destSkillDir -Force | Out-Null
                $createdSkillDir = $true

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
                Write-Utf8Lf -Path (Join-Path $destSkillDir "SKILL.md") -Content $localMd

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
            New-Item -ItemType Directory -Path $destSkillDir -Force | Out-Null
            $createdSkillDir = $true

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
            Write-Utf8Lf -Path (Join-Path $destSkillDir "SKILL.md") -Content $localMd

            $entryObj = [PSCustomObject]@{
                series  = $seriesKey
                summary = $descText
            }
            $config.local_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $entryObj
        }

        if (-not ((Get-PropNames $config.series) -contains $seriesKey)) {
            $newSeriesMeta = [PSCustomObject]@{
                title       = "$seriesKey 系列 ($seriesKey)"
                description = "$seriesKey 系列技能"
            }
            $config.series | Add-Member -NotePropertyName $seriesKey -NotePropertyValue $newSeriesMeta
        }
    } catch {
        if ($createdSkillDir -and (Test-Path -LiteralPath $destSkillDir)) {
            Remove-Item -LiteralPath $destSkillDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($createdUpDir -and (Test-Path -LiteralPath $createdUpDir)) {
            Remove-Item -LiteralPath $createdUpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        throw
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
    $isExt = (Get-PropNames $config.external_skills) -contains $Skill
    $isLoc = (Get-PropNames $config.local_skills) -contains $Skill
    if (-not $isExt -and -not $isLoc) {
        throw "Skill '$Skill' not found in sources.json"
    }
    $existingTracked = @((Get-PropNames $config.local_skills) + (Get-PropNames $config.external_skills))
    if ($To -in $existingTracked) {
        throw "Target skill '$To' already exists in sources.json"
    }
    $oldDir = Join-Path $skillsDir $Skill
    $newDir = Join-Path $skillsDir $To
    if (-not (Test-Path -LiteralPath $oldDir)) { throw "Skill folder not found: $oldDir" }
    if (Test-Path -LiteralPath $newDir) { throw "Target skill already exists: $newDir" }

    Assert-CleanWorkTree

    Rename-Item -LiteralPath $oldDir -NewName $To
    $newMd = Join-Path $newDir "SKILL.md"
    if (Test-Path -LiteralPath $newMd) {
        $raw = Get-Content -Raw -Encoding UTF8 $newMd
        $escOld = [regex]::Escape($Skill)
        $updated = $raw -replace "(?m)^name:[ \t]*$escOld[ \t]*(?=\r?$)", "name: $To"
        $updated = $updated -replace "(?m)^#[ \t]*$escOld[ \t]*(?=\r?$)", "# $To"
        Write-Utf8Lf -Path $newMd -Content $updated
    }

    $newSeries = ($To -split '_', 2)[0]
    if (-not ((Get-PropNames $config.series) -contains $newSeries)) {
        $config.series | Add-Member -NotePropertyName $newSeries -NotePropertyValue ([PSCustomObject]@{
            title       = "$newSeries 系列 ($newSeries)"
            description = "$newSeries 系列技能"
        })
    }

    if ($isExt) {
        $entry = $config.external_skills.$Skill
        $entry.series = $newSeries
        $config.external_skills.PSObject.Properties.Remove($Skill)
        $config.external_skills | Add-Member -NotePropertyName $To -NotePropertyValue $entry
    } else {
        $entry = $config.local_skills.$Skill
        $entry.series = $newSeries
        $config.local_skills.PSObject.Properties.Remove($Skill)
        $config.local_skills | Add-Member -NotePropertyName $To -NotePropertyValue $entry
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
    $isExt = (Get-PropNames $config.external_skills) -contains $Skill
    $isLoc = (Get-PropNames $config.local_skills) -contains $Skill
    if (-not $isExt -and -not $isLoc) {
        throw "Skill '$Skill' not found in sources.json"
    }

    Assert-CleanWorkTree

    if ($isExt) {
        $upRel = "$($config.external_skills.$Skill.upstream_dir)".Trim()
        $config.external_skills.PSObject.Properties.Remove($Skill)
        if ($upRel -match '^upstream/.+' -and $upRel -notmatch '(^|[\\/])\.\.([\\/]|$)') {
            $shared = $false
            foreach ($ep in $config.external_skills.PSObject.Properties) {
                if ("$($ep.Value.upstream_dir)".Trim() -eq $upRel) { $shared = $true; break }
            }
            if (-not $shared) {
                $upDir = Join-Path $repoRoot ($upRel -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                if (Test-Path -LiteralPath $upDir) {
                    Remove-Item -LiteralPath $upDir -Recurse -Force
                    $upParent = Split-Path -Parent $upDir
                    if ((Test-Path -LiteralPath $upParent) -and @(Get-ChildItem -LiteralPath $upParent -Force).Count -eq 0) {
                        Remove-Item -LiteralPath $upParent -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        }
    } else {
        $config.local_skills.PSObject.Properties.Remove($Skill)
    }

    $targetDir = Join-Path $skillsDir $Skill
    if (Test-Path -LiteralPath $targetDir) {
        Remove-Item -LiteralPath $targetDir -Recurse -Force
    }

    Save-Sources
    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    Invoke-GitPublish -CommitMsg "chore(remove): remove skill $Skill"
    Write-Output "[DONE] Removed skill $Skill (recoverable via: director.ps1 -Rollback -Skill $Skill -To HEAD~1)"
    exit 0
}

if ($GenReadme) {
    Build-CodexMeta
    Build-Readme
    exit 0
}

if ($Sync) {
    Invoke-SyncAgents
    exit 0
}

if ($History) {
    $gitArgs = @("log", "--date=short", "--pretty=format:%h | %ad | %s", "-n", "$Limit")
    if ($Skill) {
        $paths = @("skills/$Skill")
        if ((Get-PropNames $config.external_skills) -contains $Skill) {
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
        if ((Get-PropNames $config.external_skills) -contains $Skill) {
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
    Invoke-GitStdout -GitArgs @("rev-parse", "--verify", "${targetRef}^{commit}") | Out-Null

    Assert-CleanWorkTree

    # Inspect targetRef's sources.json via stdout-only git show (UTF-8 clean, no stderr noise)
    $oldSources = $null
    try {
        $oldSourcesRaw = (Invoke-GitStdout -GitArgs @("show", "${targetRef}:skills/one_skill-director/sources.json")) -join "`n"
        if ($oldSourcesRaw) { $oldSources = $oldSourcesRaw | ConvertFrom-Json }
    } catch { }

    $oldExtEntry = if ($oldSources -and ((Get-PropNames $oldSources.external_skills) -contains $Skill)) { $oldSources.external_skills.$Skill } else { $null }
    $oldLocEntry = if ($oldSources -and ((Get-PropNames $oldSources.local_skills) -contains $Skill)) { $oldSources.local_skills.$Skill } else { $null }

    $candidatePaths = @("skills/$Skill")
    if ($oldExtEntry -and $oldExtEntry.upstream_dir) {
        $candidatePaths += "$($oldExtEntry.upstream_dir)".Trim()
    } elseif ($null -eq $oldSources -and ((Get-PropNames $config.external_skills) -contains $Skill) -and $config.external_skills.$Skill.upstream_dir) {
        $candidatePaths += "$($config.external_skills.$Skill.upstream_dir)".Trim()
    }

    $restorePaths = @()
    foreach ($p in $candidatePaths) {
        $treeHit = Invoke-GitStdout -GitArgs @("ls-tree", "-d", "--name-only", $targetRef, "--", $p)
        if ($treeHit) { $restorePaths += $p }
    }
    if ($restorePaths.Count -eq 0) {
        throw "Skill '$Skill' was not found in commit '$targetRef'."
    }

    # Remove stale files added after targetRef so rollback is exact
    foreach ($p in $restorePaths) {
        if ($p -match '^(skills|upstream)/.+' -and $p -notmatch '(^|[\\/])\.\.([\\/]|$)') {
            $absP = Join-Path $repoRoot ($p -replace '/', [System.IO.Path]::DirectorySeparatorChar)
            if (Test-Path -LiteralPath $absP) { Remove-Item -LiteralPath $absP -Recurse -Force }
        }
    }

    # If rolling back from external -> local or to a different upstream_dir, clean obsolete current upstream_dir if unshared
    $curExtUp = if ((Get-PropNames $config.external_skills) -contains $Skill) { "$($config.external_skills.$Skill.upstream_dir)".Trim() } else { "" }
    $newExtUp = if ($oldExtEntry -and $oldExtEntry.upstream_dir) { "$($oldExtEntry.upstream_dir)".Trim() } else { "" }
    if ($curExtUp -and $curExtUp -ne $newExtUp -and $curExtUp -match '^upstream/.+' -and $curExtUp -notmatch '(^|[\\/])\.\.([\\/]|$)') {
        $shared = $false
        foreach ($ep in $config.external_skills.PSObject.Properties) {
            if ($ep.Name -ne $Skill -and "$($ep.Value.upstream_dir)".Trim() -eq $curExtUp) { $shared = $true; break }
        }
        if (-not $shared) {
            $curUpAbs = Join-Path $repoRoot ($curExtUp -replace '/', [System.IO.Path]::DirectorySeparatorChar)
            if (Test-Path -LiteralPath $curUpAbs) { Remove-Item -LiteralPath $curUpAbs -Recurse -Force }
        }
    }

    Write-Output "=== ROLLING BACK $Skill TO $targetRef ==="
    Invoke-Git -GitArgs (@("checkout", $targetRef, "--") + $restorePaths) | Out-Null

    # Restore/merge sources.json entry cleanly (preventing duplicate keys across local/external)
    $restoredSeries = $null
    if ($oldExtEntry) {
        if ((Get-PropNames $config.local_skills) -contains $Skill) {
            $config.local_skills.PSObject.Properties.Remove($Skill)
        }
        if ((Get-PropNames $config.external_skills) -contains $Skill) {
            $config.external_skills.$Skill = $oldExtEntry
        } else {
            $config.external_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $oldExtEntry
        }
        $restoredSeries = $oldExtEntry.series
    } elseif ($oldLocEntry) {
        if ((Get-PropNames $config.external_skills) -contains $Skill) {
            $config.external_skills.PSObject.Properties.Remove($Skill)
        }
        if ((Get-PropNames $config.local_skills) -contains $Skill) {
            $config.local_skills.$Skill = $oldLocEntry
        } else {
            $config.local_skills | Add-Member -NotePropertyName $Skill -NotePropertyValue $oldLocEntry
        }
        $restoredSeries = $oldLocEntry.series
    }

    if ($restoredSeries -and -not ((Get-PropNames $config.series) -contains $restoredSeries)) {
        $oldSeriesVal = if ($oldSources -and ((Get-PropNames $oldSources.series) -contains $restoredSeries)) {
            $oldSources.series.$restoredSeries
        } else {
            [PSCustomObject]@{ title = "$restoredSeries 系列 ($restoredSeries)"; description = "$restoredSeries 系列技能" }
        }
        $config.series | Add-Member -NotePropertyName $restoredSeries -NotePropertyValue $oldSeriesVal
    }
    if ($oldExtEntry -or $oldLocEntry) { Save-Sources }

    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    Invoke-GitPublish -CommitMsg "rollback($Skill): restore from $targetRef"
    Write-Output "[DONE] Rolled back $Skill to $targetRef."
    exit 0
}

# CheckOnly / Update flow
$trackedNames = @((Get-PropNames $config.local_skills) + (Get-PropNames $config.external_skills))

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
$allExtProps = @($config.external_skills.PSObject.Properties)
$allLocNames = Get-PropNames $config.local_skills
$targetSkills = $allExtProps
if ($Skill) {
    $targetSkills = @($allExtProps | Where-Object { $_.Name -eq $Skill })
    if ($targetSkills.Count -eq 0) {
        if ($Skill -in $allLocNames) {
            Write-Output "[LOCAL SKILL]      $Skill (no upstream wrapper docs; checking local engine release below if configured)"
        } else {
            throw "Skill '$Skill' not found in sources.json"
        }
    }
}

$headCache = @{}
$updatedNames = @()
$checkedCleanForUpdate = $false

if ($targetSkills.Count -gt 0) {
    Write-Output "=== CHECKING UPSTREAM SKILL DOC UPDATES ==="
}

foreach ($prop in $targetSkills) {
    $localName = $prop.Name
    $entry = $prop.Value
    $repoKey = "$($entry.repo)@$($entry.branch)"

    if (-not $headCache.ContainsKey($repoKey)) {
        $apiUrl = "https://api.github.com/repos/$($entry.repo)/commits/$($entry.branch)"
        $commitInfo = Invoke-ApiJson -Uri $apiUrl
        if (-not $commitInfo -or -not $commitInfo.sha) {
            throw "Failed to resolve HEAD commit for $repoKey"
        }
        $headCache[$repoKey] = $commitInfo.sha
    }

    $latestSha = $headCache[$repoKey]
    $shortLatest = $latestSha.Substring(0, [Math]::Min(7, $latestSha.Length))
    $shortLocal = if ($entry.last_commit) { $entry.last_commit.Substring(0, [Math]::Min(7, $entry.last_commit.Length)) } else { "unknown" }

    if (-not $Force -and $entry.last_commit -eq $latestSha) {
        Write-Output "[UP-TO-DATE]       $localName ($shortLatest)"
        continue
    }

    Write-Output "[UPDATE AVAILABLE] $localName : $shortLocal -> $shortLatest ($repoKey)"
    if ($CheckOnly -and -not $Update) {
        continue
    }

    if (-not $checkedCleanForUpdate) {
        Assert-CleanWorkTree
        $checkedCleanForUpdate = $true
    }

    $upstreamDst = Join-Path $repoRoot ($entry.upstream_dir -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    Fetch-SubpathFast -RepoName $entry.repo -Sha $latestSha -Sub $entry.subpath -DestinationDir $upstreamDst | Out-Null

    $entry.last_commit = $latestSha
    $entry.updated_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
    # Persist immediately after each atomic swap so sources.json stays in sync even on partial failure
    Save-Sources
    $updatedNames += "$localName($shortLocal->$shortLatest)"
    Write-Output "[UPDATED UPSTREAM] $localName -> $shortLatest (wrapper untouched)"
}

if ($Update -and $updatedNames.Count -gt 0) {
    Build-CodexMeta
    Build-Readme
    Invoke-SyncAgents

    $msg = "update: $($updatedNames -join ', ')"
    Invoke-GitPublish -CommitMsg $msg
}

# 3. Check local heavy runtime engine versions (GitHub Releases + npm packages)
if (-not $SkipEngineCheck) {
    $engineEntries = @()
    foreach ($p in $config.local_skills.PSObject.Properties) {
        if ($p.Value.runtime -and ($p.Value.runtime.release_repo -or $p.Value.runtime.npm_package)) {
            $engineEntries += [PSCustomObject]@{ name = $p.Name; rt = $p.Value.runtime }
        }
    }
    foreach ($p in $config.external_skills.PSObject.Properties) {
        if ($p.Value.runtime -and ($p.Value.runtime.release_repo -or $p.Value.runtime.npm_package)) {
            $engineEntries += [PSCustomObject]@{ name = $p.Name; rt = $p.Value.runtime }
        }
    }
    if ($Skill) {
        $engineEntries = @($engineEntries | Where-Object { $_.name -eq $Skill })
    }

    if ($engineEntries.Count -gt 0) {
        Write-Output ""
        Write-Output "=== CHECKING LOCAL ENGINE RELEASES ==="
        $tokForEng = $ghToken
        $results = @($engineEntries | Sort-Object name | ForEach-Object -ThrottleLimit 6 -Parallel {
            $e = $_
            $rt = $e.rt
            $cur = ("$($rt.version)" -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '')
            $hdr = @{ "User-Agent" = "one_skill-director" }
            if ($using:tokForEng) { $hdr["Authorization"] = "Bearer $($using:tokForEng)" }

            $attemptOk = $false
            $lastErr = ""
            for ($attempt = 1; $attempt -le 2; $attempt++) {
                try {
                    if ($rt.release_repo) {
                        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$($rt.release_repo)/releases/latest" -Headers $hdr -TimeoutSec 15
                        $latest = ("$($rel.tag_name)" -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '')
                        if ($cur -eq $latest) {
                            "[ENGINE OK]        $($e.name) (v$cur)"
                        } else {
                            "[ENGINE UPDATE]    $($e.name) : v$cur -> v$latest ($($rt.release_repo))"
                        }
                    } elseif ($rt.npm_package) {
                        $npm = Invoke-RestMethod -Uri "https://registry.npmjs.org/$($rt.npm_package)/latest" -TimeoutSec 15
                        $latest = ("$($npm.version)" -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '')
                        if ($cur -eq $latest) {
                            "[ENGINE OK]        $($e.name) ($($rt.npm_package)@$cur)"
                        } else {
                            "[ENGINE UPDATE]    $($e.name) : $cur -> $latest (npm:$($rt.npm_package))"
                        }
                    }
                    $attemptOk = $true
                    break
                } catch {
                    $lastErr = $_.Exception.Message
                    if ($attempt -lt 2) { Start-Sleep -Seconds 1 }
                }
            }
            if (-not $attemptOk) {
                "[ENGINE CHECK ERR] $($e.name) : $lastErr"
            }
        })
        foreach ($line in ($results | Sort-Object)) { Write-Output $line }
    }
}
