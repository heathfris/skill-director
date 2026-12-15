#Requires -Version 7.0
param(
    [switch]$CheckOnly, [switch]$Update, [switch]$Add, [switch]$Force,
    [switch]$History, [switch]$Diff, [switch]$Rollback, [switch]$Rename, [switch]$Remove,
    [switch]$Doctor, [switch]$SyncVersions, [switch]$Sync, [switch]$GenReadme,
    [switch]$Push, [switch]$LocalOnly, [switch]$NoMerge, [switch]$NoCommit, [switch]$NoSync, [switch]$SkipEngineCheck,
    [string[]]$Skill, [string]$Repo, [string]$Subpath, [string]$FromPath,
    [string]$Branch = "main", [string]$Summary, [string]$To, [string]$From, [int]$Limit = 15
)

$ErrorActionPreference = "Stop"
if ($Skill) { $Skill = @($Skill | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom
$pwshExe = (Get-Process -Id $PID).Path

$scriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$directorDir = Split-Path -Parent $scriptDir
$skillsDir   = Split-Path -Parent $directorDir
$repoRoot    = Split-Path -Parent $skillsDir

# Auto-reanchor when invoked via a copied or junctioned agent skills folder (Antigravity/Codex/Alma)
if (-not (Test-Path -LiteralPath (Join-Path $repoRoot ".git"))) {
    $managedPath = Join-Path $skillsDir ".skill-director-managed.json"
    $realRepo = $null
    if (Test-Path -LiteralPath $managedPath -PathType Leaf) {
        try {
            $mObj = Get-Content -Raw -Encoding UTF8 -LiteralPath $managedPath | ConvertFrom-Json
            if ($mObj.PSObject.Properties["repo_root"] -and $mObj.repo_root) {
                $cand = "$($mObj.repo_root)".Trim()
                if (Test-Path -LiteralPath (Join-Path $cand ".git")) { $realRepo = $cand }
            }
        } catch { }
    }
    if (-not $realRepo) {
        throw "Not running inside skill-director Git repository ('$repoRoot' has no .git, and no valid repo_root found in '$managedPath'). Run director.ps1 from your Git repository root."
    }
    $realScript = [System.IO.Path]::Combine($realRepo, "skills", "one_skill-director", "scripts", "director.ps1")
    if (-not (Test-Path -LiteralPath $realScript -PathType Leaf)) { throw "Resolved repo_root '$realRepo' is missing '$realScript'." }
    $global:LASTEXITCODE = 0
    & $realScript @PSBoundParameters
    exit $LASTEXITCODE
}

$sourcesPath = Join-Path $directorDir "sources.json"
$syncScript  = Join-Path $repoRoot "sync-agents.ps1"
$readmePath  = Join-Path $repoRoot "README.md"
$namingRegex = '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$'
$repoRegex   = '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'

if (-not (Test-Path -LiteralPath $sourcesPath -PathType Leaf)) { throw "Missing sources.json at $sourcesPath" }

function Write-Utf8Lf([string]$Path, [string]$Content) {
    $norm = ($Content -replace "`r`n", "`n" -replace "`r", "`n")
    if (-not $norm.EndsWith("`n")) { $norm += "`n" }
    [System.IO.File]::WriteAllText($Path, $norm, $utf8NoBom)
}

function Get-PropNames($Obj) {
    if ($null -eq $Obj) { return @() }
    return @($Obj.PSObject.Properties | ForEach-Object Name)
}

function Get-OptProp($Obj, [string]$Name, $Default = $null) {
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -eq $p) { return $Default }
    return $p.Value
}

function Normalize-VersionTag([string]$Tag) {
    if (-not $Tag) { return "" }
    return ($Tag.Trim() -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '')
}

function Format-OneLine([string]$Text, [int]$MaxLen = 0) {
    $s = (("$Text" -replace '[\r\n\t]+', ' ') -replace '\s{2,}', ' ').Trim()
    if ($MaxLen -gt 3 -and $s.Length -gt $MaxLen) { $s = $s.Substring(0, $MaxLen - 3).TrimEnd() + "..." }
    return $s
}

function Get-SingleSkillArg([string]$ActionName, [switch]$Required) {
    if (-not $Skill -or $Skill.Count -eq 0) {
        if ($Required) { throw "$ActionName requires -Skill <skill_name>" }
        return $null
    }
    if ($Skill.Count -gt 1) { throw "$ActionName accepts only a single -Skill value (got $($Skill.Count): $($Skill -join ', '))." }
    return $Skill[0]
}

function Assert-SafeSkillArg([string]$Name) {
    if ($Name -and ($Name -match '[/\\]' -or $Name -match '(^|[\\/])\.\.?([\\/]|$)' -or $Name.StartsWith('-'))) {
        throw "Unsafe -Skill value '$Name' (must not contain path separators, '..', or leading '-')."
    }
}

function Assert-SafeGitRef([string]$Ref, [string]$ParamName) {
    if ($Ref -and ($Ref.StartsWith('-') -or $Ref -match '[\r\n\s]')) {
        throw "Unsafe $ParamName value '$Ref' (must not start with '-' or contain whitespace)."
    }
}

function Resolve-TargetPath([string]$RawPath) {
    if (-not $RawPath) { return $RawPath }
    $expanded = if ($RawPath -eq "~") { $HOME }
        elseif ($RawPath -match '^~[/\\](.*)$') { Join-Path $HOME ($Matches[1] -replace '[/\\]', [System.IO.Path]::DirectorySeparatorChar) }
        else { $RawPath }
    return [Environment]::ExpandEnvironmentVariables($expanded)
}

function Join-RepoRel([string]$Rel) {
    return Join-Path $repoRoot ($Rel -replace '[/\\]', [System.IO.Path]::DirectorySeparatorChar)
}

function Format-GitHubPath([string]$Path) {
    if (-not $Path) { return "" }
    return (($Path.Trim('/') -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
}

$config = Get-Content -Raw -Encoding UTF8 -LiteralPath $sourcesPath | ConvertFrom-Json
foreach ($sec in @("series", "agent_targets", "local_skills", "external_skills")) {
    if ($null -eq (Get-OptProp $config $sec)) {
        $config | Add-Member -NotePropertyName $sec -NotePropertyValue ([PSCustomObject]@{}) -Force
    }
}

$headers = @{ "User-Agent" = "one_skill-director" }
$script:ghToken = ""
$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if ($ghCmd) {
    try {
        $tok = (& $ghCmd.Source auth token 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 0 -and $tok) {
            $script:ghToken = $tok
            $headers["Authorization"] = "Bearer $($script:ghToken)"
        }
    } catch { }
}

function Get-AllSkillEntries {
    $list = @()
    foreach ($p in $config.local_skills.PSObject.Properties)    { $list += [PSCustomObject]@{ name = $p.Name; kind = "local";    entry = $p.Value } }
    foreach ($p in $config.external_skills.PSObject.Properties) { $list += [PSCustomObject]@{ name = $p.Name; kind = "external"; entry = $p.Value } }
    return $list
}

function Ensure-SeriesRegistered([string]$SeriesKey, $FallbackMeta = $null) {
    if (-not $SeriesKey -or ((Get-PropNames $config.series) -contains $SeriesKey)) { return }
    $val = if ($null -ne $FallbackMeta) { $FallbackMeta } else {
        [PSCustomObject]@{ title = "$SeriesKey 系列 ($SeriesKey)"; description = "$SeriesKey 系列技能" }
    }
    $config.series | Add-Member -NotePropertyName $SeriesKey -NotePropertyValue $val
}

function Get-SkillGitPaths([string]$SkillName) {
    Assert-SafeSkillArg $SkillName
    $paths = @("skills/$SkillName")
    if ((Get-PropNames $config.external_skills) -contains $SkillName) {
        $upDir = Get-OptProp $config.external_skills.$SkillName "upstream_dir" ""
        if ($upDir) { $paths += $upDir }
    }
    return $paths
}

function Remove-UnsharedUpstreamDir([string]$UpRel, [string]$ExcludeSkill = "") {
    $rel = "$UpRel".Trim()
    if (-not ($rel -match '^upstream/.+' -and $rel -notmatch '(^|[\\/])\.\.([\\/]|$)')) { return }
    foreach ($ep in $config.external_skills.PSObject.Properties) {
        if ($ep.Name -ne $ExcludeSkill -and ("$(Get-OptProp $ep.Value 'upstream_dir' '')".Trim() -eq $rel)) { return }
    }
    $upDir = Join-RepoRel $rel
    if (Test-Path -LiteralPath $upDir) {
        Remove-Item -LiteralPath $upDir -Recurse -Force
        $upParent = Split-Path -Parent $upDir
        if ((Test-Path -LiteralPath $upParent) -and @(Get-ChildItem -LiteralPath $upParent -Force).Count -eq 0) {
            Remove-Item -LiteralPath $upParent -Force -ErrorAction SilentlyContinue
        }
    }
}

function Extract-SkillDescription([string]$MdPath) {
    if (-not $MdPath -or -not (Test-Path -LiteralPath $MdPath -PathType Leaf)) { return "" }
    $raw = (Get-Content -Raw -Encoding UTF8 -LiteralPath $MdPath) -replace "`r`n", "`n"
    if ($raw -notmatch '(?s)\A---[ \t]*\n(.*?)\n---[ \t]*(?:\n|\z)') { return "" }
    $fm = $Matches[1]
    if ($fm -match '(?m)^description:[ \t]*[>|][+-]?[ \t]*\n((?:[ \t]+[^\n]*\n?|[ \t]*\n)+)') {
        $block = ($Matches[1] -split "`n" | Where-Object { $_ -match '^[ \t]+\S' } | ForEach-Object { $_.Trim() }) -join ' '
        return Format-OneLine $block 140
    }
    if ($fm -match '(?m)^description:[ \t]*(.+)$') {
        $val = $Matches[1].Trim()
        if ($val.Length -ge 2 -and (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'")))) {
            $val = $val.Substring(1, $val.Length - 2)
        }
        return Format-OneLine $val 140
    }
    return ""
}

function Resolve-GitExe {
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $cfgGit = Get-OptProp $config "git_exe" ""
    if ($cfgGit -and (Test-Path -LiteralPath $cfgGit)) { return $cfgGit }
    foreach ($p in @("C:\Program Files\Git\cmd\git.exe", "C:\Program Files (x86)\Git\cmd\git.exe", "F:\Backend\Git\Git\cmd\git.exe")) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    throw "未找到 git.exe：请先安装 Git 并加入 PATH。"
}

function Invoke-Git([string[]]$GitArgs) {
    $output = & (Resolve-GitExe) -C $repoRoot @GitArgs 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed (exit $LASTEXITCODE): $($output -join "`n")" }
    return $output
}

function Invoke-GitStdout([string[]]$GitArgs) {
    $output = & (Resolve-GitExe) -C $repoRoot @GitArgs 2>$null
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed (exit $LASTEXITCODE)" }
    return $output
}

function Get-DefaultBranch {
    try {
        $sym = (Invoke-GitStdout @("symbolic-ref", "--short", "refs/remotes/origin/HEAD") | Out-String).Trim()
        if ($sym -match '^origin/(.+)$') { return $Matches[1] }
    } catch { }
    $git = Resolve-GitExe
    foreach ($b in @("main", "master")) {
        & $git -C $repoRoot show-ref --verify --quiet "refs/heads/$b" 2>$null
        if ($LASTEXITCODE -eq 0) { return $b }
    }
    return "main"
}

function Assert-PublishBranchReady {
    $cur = (Invoke-GitStdout @("rev-parse", "--abbrev-ref", "HEAD") | Out-String).Trim()
    if (-not $cur -or $cur -eq "HEAD") {
        throw "Detached HEAD is not supported for publishing; checkout a branch first or pass -NoCommit."
    }
    $base = Get-DefaultBranch
    if (-not $LocalOnly) {
        if ($cur -ne $base) {
            throw "Refusing to auto-PR from non-base branch '$cur' (expected '$base'). Switch to '$base' or pass -LocalOnly / -NoCommit."
        }
        if (-not $ghCmd) { throw "gh CLI not found; install/authenticate gh or re-run with -LocalOnly." }
    }
    return [PSCustomObject]@{ current = $cur; base = $base }
}

function Assert-CleanWorkTree {
    if ($NoCommit) { return }
    $dirty = Invoke-GitStdout @("status", "--porcelain")
    if ($dirty) { throw "Working tree has uncommitted changes; commit/stash them first or pass -NoCommit:`n$($dirty -join "`n")" }
    [void](Assert-PublishBranchReady)
}

function Invoke-WithRetry([scriptblock]$Action, [string]$Label, [int]$MaxAttempts = 2, [int]$DelaySeconds = 3) {
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try { return (& $Action) } catch {
            if ($attempt -eq $MaxAttempts) { throw }
            Write-Warning "$Label failed (attempt $attempt/$MaxAttempts): $($_.Exception.Message). Retrying in ${DelaySeconds}s..."
            Start-Sleep -Seconds $DelaySeconds
        }
    }
}

function Invoke-GitPublish([string]$CommitMsg = "chore(skills): automated skill-director update") {
    if ($NoCommit) { return }

    $lintFile = [System.IO.Path]::Combine($repoRoot, "tests", "lint.ps1")
    if (Test-Path -LiteralPath $lintFile -PathType Leaf) {
        $lintOut = & $pwshExe -NoProfile -File $lintFile -RepoRoot $repoRoot 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) { throw "Local lint failed before commit:`n$($lintOut -join "`n")" }
    }

    Invoke-Git @("add", "-A") | Out-Null
    if (-not (Invoke-GitStdout @("status", "--porcelain"))) {
        Write-Output "No changes to commit."
        return
    }

    $baseBranch = (Assert-PublishBranchReady).base
    if ($LocalOnly) {
        Invoke-Git @("commit", "-m", $CommitMsg) | ForEach-Object { Write-Output $_ }
        if ($Push) {
            Invoke-WithRetry { Invoke-Git @("push", "origin", "HEAD") | ForEach-Object { Write-Output $_ } } "git push"
        }
        return
    }

    $workBranch = "chore/director-" + (Get-Date -Format "yyyyMMdd-HHmmss")
    Invoke-Git @("checkout", "-b", $workBranch) | Out-Null
    $committed = $false
    $merged = $false

    try {
        Invoke-Git @("commit", "-m", $CommitMsg) | ForEach-Object { Write-Output $_ }
        $committed = $true

        Write-Output "=== PUSHING BRANCH $workBranch & OPENING GITHUB PR ==="
        Invoke-WithRetry { Invoke-Git @("push", "-u", "origin", $workBranch) | ForEach-Object { Write-Output $_ } } "git push $workBranch"

        Push-Location $repoRoot
        try {
            $prUrl = Invoke-WithRetry {
                $out = (& $ghCmd.Source pr create --base $baseBranch --head $workBranch --title $CommitMsg --body "Automated PR created by ``one_skill-director``. Verified by local lint and GitHub Actions CI. One-click Revert available on GitHub." 2>&1 | Out-String).Trim()
                if ($LASTEXITCODE -ne 0) { throw "gh pr create failed (exit $LASTEXITCODE): $out" }
                return $out
            } "gh pr create"
            Write-Output "[PR CREATED] $prUrl"

            if ($NoMerge) {
                Write-Output "[INFO] -NoMerge specified; PR left open ($prUrl) on branch '$workBranch'."
                return
            }

            Write-Output "=== WAITING FOR GITHUB ACTIONS CI ==="
            $checksReady = $false
            for ($i = 0; $i -lt 10; $i++) {
                $probe = (& $ghCmd.Source pr checks $workBranch 2>&1 | Out-String)
                if ($LASTEXITCODE -eq 0 -or $probe -notmatch "no checks reported") { $checksReady = $true; break }
                Start-Sleep -Seconds 3
            }
            if (-not $checksReady) { Write-Warning "No GitHub Actions checks reported after 30s; proceeding to watch once." }

            & $ghCmd.Source pr checks $workBranch --watch --interval 5
            if ($LASTEXITCODE -ne 0) { throw "GitHub Actions CI failed on PR ($prUrl); merge aborted so $baseBranch stays clean." }

            Write-Output "=== CI PASSED: AUTO-MERGING PR & SYNCING $baseBranch ==="
            Invoke-WithRetry {
                $mOut = (& $ghCmd.Source pr merge $workBranch --merge --delete-branch 2>&1 | Out-String).Trim()
                if ($LASTEXITCODE -ne 0) {
                    if ($mOut -match 'already merged') {
                        $stJson = (& $ghCmd.Source pr view $workBranch --json state 2>$null | Out-String).Trim()
                        if ($LASTEXITCODE -eq 0 -and $stJson -match '"state"\s*:\s*"MERGED"') {
                            Write-Output "[INFO] PR already merged on GitHub; continuing local sync."
                            return
                        }
                    }
                    throw "gh pr merge failed (exit $LASTEXITCODE) for PR ($prUrl): $mOut"
                }
            } "gh pr merge"
            $merged = $true
        } finally {
            Pop-Location
        }

        if (((Invoke-GitStdout @("rev-parse", "--abbrev-ref", "HEAD") | Out-String).Trim()) -ne $baseBranch) {
            Invoke-Git @("checkout", $baseBranch) | Out-Null
        }
        Invoke-WithRetry { Invoke-Git @("pull", "--ff-only", "origin", $baseBranch) | Out-Null } "git pull $baseBranch"
        Write-Output "[MERGED] $prUrl -> $baseBranch (revert anytime on GitHub)"
    } finally {
        if (-not $merged) {
            try {
                if (((Invoke-GitStdout @("rev-parse", "--abbrev-ref", "HEAD") | Out-String).Trim()) -eq $workBranch) {
                    Invoke-Git @("checkout", $baseBranch) | Out-Null
                    if (-not $committed) { Invoke-Git @("branch", "-D", $workBranch) | Out-Null }
                    else { Write-Output "[INFO] Switched working tree back to '$baseBranch' (branch '$workBranch' preserved)." }
                }
            } catch { Write-Warning "Could not switch back to '$baseBranch': $($_.Exception.Message)" }
        }
    }
}

function Invoke-ApiJson([string]$Uri) {
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            return Invoke-RestMethod -Uri $Uri -Headers $headers -TimeoutSec 25
        } catch {
            $resp = $_.Exception.Response
            $code = if ($resp -and $resp.StatusCode) { [int]$resp.StatusCode } else { 0 }
            if ($code -eq 401 -and $headers.ContainsKey("Authorization")) {
                Write-Warning "GitHub token returned 401 Unauthorized; falling back to unauthenticated requests for public repos."
                $headers.Remove("Authorization")
                $script:ghToken = ""
                continue
            }
            if ($code -in @(403, 429) -and $resp) {
                $remVals = $null; $rstVals = $null
                if ($resp.Headers.TryGetValues("X-RateLimit-Remaining", [ref]$remVals) -and ($remVals | Select-Object -First 1) -eq "0") {
                    $resetStr = "unknown"
                    if ($resp.Headers.TryGetValues("X-RateLimit-Reset", [ref]$rstVals)) {
                        try { $resetStr = [DateTimeOffset]::FromUnixTimeSeconds([long]($rstVals | Select-Object -First 1)).ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss zzz") } catch { }
                    }
                    throw "GitHub API rate limit exceeded (HTTP $code; resets at $resetStr). Run 'gh auth login' to increase quota."
                }
            }
            if ($attempt -eq 3 -or $code -eq 404) { throw }
            Start-Sleep -Seconds 1
        }
    }
}

function Collect-ContentsFiles([string]$RepoName, [string]$Sha, [string]$Sub, [string]$RelBase = "") {
    $encSub = Format-GitHubPath $Sub
    $apiUrl = if ($encSub) { "https://api.github.com/repos/$RepoName/contents/${encSub}?ref=$Sha" } else { "https://api.github.com/repos/$RepoName/contents?ref=$Sha" }
    $items = Invoke-ApiJson $apiUrl
    if ($items -isnot [System.Array]) { $items = @($items) }

    $list = @()
    foreach ($item in $items) {
        $rel = if ($RelBase) { "$RelBase/$($item.name)" } else { $item.name }
        if ($item.type -eq "file" -and $item.download_url) { $list += [PSCustomObject]@{ path = $item.path; rel = $rel } }
        elseif ($item.type -eq "dir") { $list += Collect-ContentsFiles $RepoName $Sha $item.path $rel }
    }
    return $list
}

function Get-RepoTreeBlobs([string]$RepoName, [string]$Sha) {
    $treeResp = Invoke-ApiJson "https://api.github.com/repos/$RepoName/git/trees/${Sha}?recursive=1"
    $blobs = if ($treeResp -and $treeResp.tree) {
        @($treeResp.tree | Where-Object { $_.type -eq "blob" -and $_.mode -ne "120000" })
    } else { @() }
    return [PSCustomObject]@{ truncated = [bool]($treeResp -and $treeResp.truncated); blobs = $blobs }
}

function Stage-SubpathFast([string]$RepoName, [string]$Sha, [string]$Sub, [string]$DestinationDir) {
    $cleanSub = if ($Sub) { $Sub.Trim('/') } else { "" }
    $files = @()
    $treeInfo = Get-RepoTreeBlobs $RepoName $Sha
    if ($treeInfo.truncated) {
        $files = @(Collect-ContentsFiles $RepoName $Sha $cleanSub)
    } else {
        $prefix = if ($cleanSub) { "$cleanSub/" } else { "" }
        foreach ($b in $treeInfo.blobs) {
            if ($prefix -eq "") { $files += [PSCustomObject]@{ path = $b.path; rel = $b.path } }
            elseif ($b.path.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $files += [PSCustomObject]@{ path = $b.path; rel = $b.path.Substring($prefix.Length) }
            }
        }
    }
    if ($files.Count -eq 0) { throw "No files found under '$cleanSub' in $RepoName@$Sha" }

    $parentOfDst = Split-Path -Parent $DestinationDir
    New-Item -ItemType Directory -Path $parentOfDst -Force | Out-Null
    $stageDir = Join-Path $parentOfDst (".stage_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    $stageFullPrefix = [System.IO.Path]::GetFullPath($stageDir).TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar

    try {
        # Guard against Zip-Slip, reserved Windows device names, and case-insensitive collisions
        $reservedRx = '^(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)'
        $seenRelCI = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

        foreach ($f in $files) {
            $rel = "$($f.rel)"
            if (-not $rel -or $rel.StartsWith('/') -or $rel.Contains('\') -or $rel.Contains(':') -or $rel -match '[\x00-\x1F]') {
                throw "Rejected unsafe upstream file path '$rel' in $RepoName@$Sha"
            }
            foreach ($seg in ($rel -split '/')) {
                if (-not $seg -or $seg -eq '.' -or $seg -eq '..' -or $seg -match $reservedRx) {
                    throw "Rejected unsafe path segment '$seg' in upstream file '$rel'"
                }
            }
            if (-not $seenRelCI.Add($rel)) { throw "Case-insensitive filename collision detected in upstream path '$rel'" }
            $fullDst = [System.IO.Path]::GetFullPath((Join-Path $stageDir ($rel -replace '/', [System.IO.Path]::DirectorySeparatorChar)))
            if (-not $fullDst.StartsWith($stageFullPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Zip-Slip path escape blocked for upstream file '$rel' -> '$fullDst'"
            }
            $parent = Split-Path -Parent $fullDst
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        }

        $tokCopy = $script:ghToken
        $curlBin = if ($IsWindows) { "curl.exe" } else { "curl" }
        $errors = @($files | ForEach-Object -ThrottleLimit 8 -Parallel {
            $ErrorActionPreference = "Continue"
            $f = $_
            try {
                $dstFile = Join-Path $using:stageDir ($f.rel -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                $encPath = (($f.path.Trim('/') -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
                $curlArgs = @("-fsSL", "--retry", "2", "--retry-max-time", "20", "--connect-timeout", "15", "--max-time", "45")
                if ($using:tokCopy) {
                    $fileUrl = "https://api.github.com/repos/$($using:RepoName)/contents/${encPath}?ref=$($using:Sha)"
                    $curlArgs += @("-H", "Accept: application/vnd.github.raw", "-H", "User-Agent: one_skill-director", "-o", $dstFile, $fileUrl)
                    $safeTok = $using:tokCopy -replace '\\', '\\' -replace '"', '\"'
                    $cOut = "header = `"Authorization: Bearer $safeTok`"" | & $using:curlBin --config - @curlArgs 2>&1 | ForEach-Object { "$_" }
                } else {
                    $fileUrl = "https://raw.githubusercontent.com/$($using:RepoName)/$($using:Sha)/$encPath"
                    $cOut = & $using:curlBin @curlArgs -o $dstFile $fileUrl 2>&1 | ForEach-Object { "$_" }
                }
                if ($LASTEXITCODE -ne 0) {
                    $detail = (($cOut | Where-Object { $_ -and $_.Trim() }) -join ' ').Trim()
                    "curl failed ($LASTEXITCODE) for $($f.path)$(if ($detail) { ": $detail" })"
                }
            } catch {
                "download exception for $($f.path): $($_.Exception.Message)"
            }
        } | Where-Object { $_ })

        if ($errors.Count -gt 0) { throw "Parallel download error(s): $($errors -join '; ')" }
        return $stageDir
    } catch {
        if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
        throw
    }
}

function Swap-StagedDir([string]$StageDir, [string]$DestinationDir) {
    $backupDir = $null
    try {
        if (Test-Path -LiteralPath $DestinationDir) {
            $backupDir = Join-Path (Split-Path -Parent $DestinationDir) (".bak_" + [guid]::NewGuid().ToString("N"))
            Move-Item -LiteralPath $DestinationDir -Destination $backupDir
        }
        Move-Item -LiteralPath $StageDir -Destination $DestinationDir
        if ($backupDir -and (Test-Path -LiteralPath $backupDir)) { Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue }
    } catch {
        if ($backupDir -and (Test-Path -LiteralPath $backupDir) -and -not (Test-Path -LiteralPath $DestinationDir)) {
            Move-Item -LiteralPath $backupDir -Destination $DestinationDir -ErrorAction SilentlyContinue
        }
        throw
    }
}

function Build-CodexMeta {
    $count = 0
    foreach ($item in (Get-AllSkillEntries)) {
        $skillDir = Join-Path $skillsDir $item.name
        if (-not (Test-Path -LiteralPath $skillDir -PathType Container)) { continue }
        $agentsDir = Join-Path $skillDir "agents"
        New-Item -ItemType Directory -Path $agentsDir -Force | Out-Null
        $escapedSummary = (Format-OneLine "$($item.entry.summary)") -replace '\\', '\\' -replace '"', '\"'
        Write-Utf8Lf (Join-Path $agentsDir "openai.yaml") "interface:`n  display_name: `"$($item.name)`"`n  short_description: `"$escapedSummary`"`n"
        $count++
    }
    Write-Output "[CODEX] Generated agents/openai.yaml for $count skill(s) (Style A: exact invoke name + concise summary)"
}

function Save-Sources { Write-Utf8Lf $sourcesPath ($config | ConvertTo-Json -Depth 10) }

function Build-Readme {
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine(@'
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
'@)

    $allRows = @()
    $heavyRows = @()
    foreach ($item in (Get-AllSkillEntries)) {
        $v = $item.entry
        $rt = Get-OptProp $v "runtime"
        if ($rt) { $heavyRows += [PSCustomObject]@{ name = $item.name; runtime = $rt } }
        if ($item.kind -eq "local") {
            $rtVer = Get-OptProp $rt "version" ""; $rtRepo = Get-OptProp $rt "release_repo" ""
            $ver = if ($rtVer) { '`' + "v$rtVer" + '`' } else { "—" }
            $src = if ($rtRepo) { "[$rtRepo](https://github.com/$rtRepo)" } else { "Local" }
            $allRows += [PSCustomObject]@{ name = $item.name; actual_name = '`' + $item.name + '`'; series = $v.series; type = "本地自建"; summary = $v.summary; source = $src; version = $ver }
        } else {
            $lc = Get-OptProp $v "last_commit" ""
            $shortSha = if ($lc) { '`' + $lc.Substring(0, [Math]::Min(7, $lc.Length)) + '`' } else { '`pending`' }
            $repoUrl = if ($v.subpath) { "https://github.com/$($v.repo)/tree/$($v.branch)/$($v.subpath)" } else { "https://github.com/$($v.repo)/tree/$($v.branch)" }
            $allRows += [PSCustomObject]@{ name = $item.name; actual_name = "[``$($v.upstream_name)``]($($v.upstream_dir)/SKILL.md)"; series = $v.series; type = "艺名壳"; summary = $v.summary; source = "[$($v.repo)]($repoUrl)"; version = $shortSha }
        }
    }

    foreach ($sp in $config.series.PSObject.Properties) {
        $rows = @($allRows | Where-Object { $_.series -eq $sp.Name } | Sort-Object name)
        if ($rows.Count -eq 0) { continue }
        [void]$sb.AppendLine("`n### $($sp.Value.title)`n`n$($sp.Value.description)`n")
        [void]$sb.AppendLine("| 调用名 | 实际 name | 类型 | 简介 | 上游来源 | 版本 |")
        [void]$sb.AppendLine("| :--- | :--- | :--- | :--- | :--- | :--- |")
        foreach ($r in $rows) {
            $summaryClean = (Format-OneLine "$($r.summary)") -replace '\|', '\|'
            [void]$sb.AppendLine("| [``$($r.name)``](skills/$($r.name)/SKILL.md) | $($r.actual_name) | $($r.type) | $summaryClean | $($r.source) | $($r.version) |")
        }
    }

    if ($heavyRows.Count -gt 0) {
        [void]$sb.AppendLine("`n## 本地引擎依赖（大型工具型 Skill，换新电脑按需安装）`n")
        [void]$sb.AppendLine("轻量型 Skill 克隆同步后即可直接使用；以下大型工具型 Skill 的软件本体独立存放在 ``D:\project_github\``（不入本仓库），换新电脑后运行 ``director.ps1 -Doctor`` 检查并验证可执行状态：`n")
        [void]$sb.AppendLine("| Skill | 本地引擎目录 | 依赖 | 验证命令 |")
        [void]$sb.AppendLine("| :--- | :--- | :--- | :--- |")
        foreach ($h in ($heavyRows | Sort-Object name)) {
            $rt = $h.runtime
            $reqClean = (Format-OneLine "$(Get-OptProp $rt 'requires' '')") -replace '\|', '\|'
            $verClean = (Format-OneLine "$(Get-OptProp $rt 'verify' '')") -replace '\|', '\|'
            $dirClean = (Format-OneLine "$(Get-OptProp $rt 'dir' '')") -replace '\|', '\|'
            [void]$sb.AppendLine("| ``$($h.name)`` | ``$dirClean`` | $reqClean | ``$verClean`` |")
        }
    }

    [void]$sb.AppendLine(@'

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
'@)
    [void]$sb.AppendLine('*Auto-generated by `one_skill-director` on ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz') + '*')

    Write-Utf8Lf $readmePath $sb.ToString()
    Write-Output "[README] Regenerated $readmePath"
}

function Invoke-SyncAgents {
    if ($NoSync) { return }
    & $pwshExe -NoProfile -File $syncScript
    if ($LASTEXITCODE -ne 0) { throw "sync-agents.ps1 exited with code $LASTEXITCODE" }
}

function Complete-Mutation([string]$CommitMsg) {
    Save-Sources
    Build-CodexMeta
    Build-Readme
    Invoke-GitPublish $CommitMsg
    if ($NoMerge -and -not $NoCommit -and -not $LocalOnly) {
        Write-Output "[INFO] Skipping agent sync because -NoMerge left changes on the PR branch."
        return
    }
    Invoke-SyncAgents
}

# Reject conflicting action flags upfront; default to -CheckOnly if none supplied
$selectedActions = @(@("CheckOnly","Update","Add","History","Diff","Rollback","Rename","Remove","Doctor","Sync","GenReadme") |
    Where-Object { (Get-Variable -Name $_ -ValueOnly).IsPresent } | ForEach-Object { "-$_" })
if ($selectedActions.Count -gt 1) { throw "Conflicting action flags: $($selectedActions -join ', '). Specify only one action at a time." }
if ($selectedActions.Count -eq 0) { $CheckOnly = $true }

if ($Doctor) {
    if ($SyncVersions) { Assert-CleanWorkTree }
    if ($IsWindows) {
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $merged = [System.Collections.Generic.List[string]]::new()
        foreach ($seg in (($env:PATH -split ';') + (([Environment]::GetEnvironmentVariable("Path", "Machine")) -split ';') + (([Environment]::GetEnvironmentVariable("Path", "User")) -split ';'))) {
            $clean = if ($seg) { $seg.Trim() } else { "" }
            if ($clean -and $seen.Add($clean.TrimEnd('\'))) { [void]$merged.Add($clean) }
        }
        $env:PATH = $merged -join ";"
    }

    Write-Output "=== LOCAL RUNTIME ENGINE CHECK (LIVE VERIFY) ==="
    $allEntries = Get-AllSkillEntries
    $knownNames = @($allEntries | ForEach-Object name)
    $all = @($allEntries | Where-Object { $null -ne (Get-OptProp $_.entry "runtime") } | ForEach-Object { [PSCustomObject]@{ name = $_.name; runtime = $_.entry.runtime } })

    if ($Skill -and $Skill.Count -gt 0) {
        foreach ($s in $Skill) { if ($s -notin $knownNames) { throw "Skill '$s' not found in sources.json" } }
        $matched = @($all | Where-Object { $_.name -in $Skill })
        foreach ($s in $Skill) { if ($s -notin ($matched | ForEach-Object name)) { Write-Output "[LIGHT]   $s has no local runtime engine requirement." } }
        $all = $matched
        if ($all.Count -eq 0) { exit 0 }
    }

    $okCount = 0; $failCount = 0; $unverifiedCount = 0; $syncedVers = @()
    foreach ($item in ($all | Sort-Object name)) {
        $rt = $item.runtime
        $resolvedDir = Resolve-TargetPath (Get-OptProp $rt "dir" "")
        $rtVerify = "$(Get-OptProp $rt 'verify' '')".Trim()
        if ($resolvedDir -and -not (Test-Path -LiteralPath $resolvedDir)) {
            $failCount++
            Write-Output "[MISSING] $($item.name) -> $resolvedDir"
            Write-Output "          Install: $(Get-OptProp $rt 'install' '')"
            continue
        }
        if (-not $rtVerify) {
            $unverifiedCount++
            Write-Output "[UNVERIFIED] $($item.name) -> $resolvedDir (no verify command configured)"
            continue
        }
        if ($rtVerify -match '[&|><;`$\r\n]') {
            $failCount++
            Write-Output "[BROKEN]  $($item.name) -> rejected unsafe shell metacharacters in verify command"
            continue
        }

        $liveOut = ""; $liveOk = $true
        try {
            $prevEap = $ErrorActionPreference; $ErrorActionPreference = "Continue"
            try {
                $rawOut = if ($IsWindows) { & cmd /c $rtVerify 2>&1 | ForEach-Object { "$_" } } else { & sh -c $rtVerify 2>&1 | ForEach-Object { "$_" } }
                $exitCode = $LASTEXITCODE
            } finally { $ErrorActionPreference = $prevEap }
            $firstLine = ($rawOut | Where-Object { $_ -and $_.Trim() -ne "" } | Select-Object -First 1)
            $liveOut = if ($firstLine) { $firstLine.Trim() } else { "exit=$exitCode" }
            if ($exitCode -ne 0) { $liveOk = $false }
        } catch { $liveOk = $false; $liveOut = $_.Exception.Message }

        if ($liveOk) {
            $okCount++
            Write-Output "[READY]   $($item.name) -> $liveOut"
            if ($SyncVersions) {
                $liveVer = if ($liveOut -match '\b(\d{4}\.\d{2}\.\d{2}(?:\.\d+)?)\b') { $Matches[1] } elseif ($liveOut -match '\b(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)\b') { $Matches[1] } else { $null }
                $oldVer = "$(Get-OptProp $rt 'version' '')".Trim()
                $hasTracker = [bool]((Get-OptProp $rt "release_repo") -or (Get-OptProp $rt "npm_package") -or $oldVer)
                if ($liveVer -and $hasTracker -and $liveVer -ne $oldVer) {
                    $rt | Add-Member -NotePropertyName "version" -NotePropertyValue $liveVer -Force
                    $req = Get-OptProp $rt "requires" ""
                    if ($req -and $oldVer) { $rt.requires = $req -replace ("v" + [regex]::Escape($oldVer)), "v$liveVer" }
                    $syncedVers += "$($item.name)(v$oldVer->v$liveVer)"
                    Write-Output "          [SYNC VER] $($item.name): $oldVer -> $liveVer"
                }
            }
        } else {
            $failCount++
            Write-Output "[BROKEN]  $($item.name) -> $resolvedDir | verify failed: $liveOut"
        }
    }

    if ($SyncVersions -and $syncedVers.Count -gt 0) { Complete-Mutation "chore(runtime): sync versions $($syncedVers -join ', ')" }
    Write-Output "`nSummary: $okCount/$($all.Count) verified live, $unverifiedCount unverified, $failCount missing/broken. All light skills need no extra engine."
    if ($failCount -gt 0) { exit 1 }
    exit 0
}

if ($Add) {
    $skillName = Get-SingleSkillArg "-Add" -Required
    if ($skillName -notmatch $namingRegex) { throw "Skill name '$skillName' violates naming rule <series>_<kebab-case> (lowercase)." }
    if ($Repo -and $FromPath) { throw "-Add cannot combine -Repo and -FromPath; choose one source." }
    if ($skillName -in @((Get-AllSkillEntries) | ForEach-Object name)) { throw "Skill '$skillName' is already registered in sources.json." }
    $destSkillDir = Join-Path $skillsDir $skillName
    if (Test-Path -LiteralPath $destSkillDir) { throw "Skill already exists: $destSkillDir" }

    $explicitSummary = $null
    if ($Summary) {
        $explicitSummary = Format-OneLine $Summary
        if ($explicitSummary.Length -lt 4) { throw "-Summary must be at least 4 characters (got '$explicitSummary')." }
    }
    Assert-CleanWorkTree

    $seriesKey = ($skillName -split '_', 2)[0]
    $skillSlug = ($skillName -split '_', 2)[1]
    $createdSkillDir = $false; $createdUpDir = $null; $stagedAddDir = $null

    try {
        if ($FromPath) {
            $srcDir = Resolve-TargetPath $FromPath
            if (-not (Test-Path -LiteralPath $srcDir -PathType Container)) { throw "-FromPath directory not found: $srcDir" }
            Copy-Item -LiteralPath $srcDir -Destination $destSkillDir -Recurse -Force
            $createdSkillDir = $true
            $copiedGit = Join-Path $destSkillDir ".git"
            if (Test-Path -LiteralPath $copiedGit) { Remove-Item -LiteralPath $copiedGit -Recurse -Force }

            $destMd = Join-Path $destSkillDir "SKILL.md"
            $autoDesc = Extract-SkillDescription $destMd
            $descText = if ($explicitSummary) { $explicitSummary } elseif ($autoDesc.Length -ge 4) { $autoDesc } else { "$skillName 技能" }

            if (Test-Path -LiteralPath $destMd -PathType Leaf) {
                $rawMd = (Get-Content -Raw -Encoding UTF8 -LiteralPath $destMd) -replace "`r`n", "`n"
                if ($rawMd -match '(?s)\A---[ \t]*\n(.*?)\n---[ \t]*(?:\n|\z)') {
                    $fm = $Matches[1]; $rest = $rawMd.Substring($Matches[0].Length)
                    $fm = if ($fm -match '(?m)^name:[ \t]*.*$') { $fm -replace '(?m)^name:[ \t]*.*$', "name: $skillName" } else { "name: $skillName`n$fm" }
                    if (-not (($fm -match '(?m)^description:[ \t]*(?![>|][+-]?[ \t]*$)\S') -or ($fm -match '(?m)^description:[ \t]*[>|][+-]?[ \t]*\n(?:[ \t]*\n)*[ \t]+\S'))) {
                        $fm = "$fm`ndescription: >-`n  $descText"
                    }
                    Write-Utf8Lf $destMd "---`n$fm`n---`n$rest"
                } else {
                    Write-Utf8Lf $destMd "---`nname: $skillName`ndescription: >-`n  $descText`n---`n`n$rawMd"
                }
            } else {
                Write-Utf8Lf $destMd "---`nname: $skillName`ndescription: >-`n  $descText`n---`n`n# $skillName`n`n$descText`n"
            }
            $config.local_skills | Add-Member -NotePropertyName $skillName -NotePropertyValue ([PSCustomObject]@{ series = $seriesKey; summary = $descText })
        } elseif ($Repo) {
            # Normalize pasted GitHub URLs (https://github.com/owner/repo[/tree/branch[/subpath]])
            $cleanRepo = ($Repo.Trim() -replace '[?#].*$', '').TrimEnd('/')
            $branchFromUrl = $false
            if ($cleanRepo -match '^https?://github\.com/([^/\s]+)/([^/\s]+?)(?:\.git)?(?:/tree/([^/\s]+)(?:/(.*))?)?$') {
                $cleanRepo = "$($Matches[1])/$($Matches[2])"
                if ($Matches[3] -and -not $PSBoundParameters.ContainsKey("Branch")) { $Branch = $Matches[3]; $branchFromUrl = $true }
                if ($Matches[4] -and -not $Subpath) { $Subpath = $Matches[4].Trim('/') }
            } elseif ($cleanRepo.EndsWith('.git', [System.StringComparison]::OrdinalIgnoreCase)) {
                $cleanRepo = $cleanRepo.Substring(0, $cleanRepo.Length - 4)
            }
            if ($cleanRepo -notmatch $repoRegex -or $cleanRepo -match '(^|/)\.\.?(/|$)') {
                throw "Invalid -Repo '$Repo' (expected 'owner/repo' or GitHub URL)."
            }
            $Repo = $cleanRepo
            Assert-SafeGitRef $Branch "-Branch"
            if ($Branch -match '["\r\n]') { throw "Invalid characters in -Branch '$Branch'." }

            $repoMeta = $null
            try { $repoMeta = Invoke-ApiJson "https://api.github.com/repos/$Repo" } catch { }
            if (-not $PSBoundParameters.ContainsKey("Branch") -and -not $branchFromUrl -and $repoMeta -and $repoMeta.default_branch) { $Branch = $repoMeta.default_branch }

            $encBranch = [uri]::EscapeDataString($Branch)
            $commitInfo = Invoke-ApiJson "https://api.github.com/repos/$Repo/commits/$encBranch"
            if (-not $commitInfo -or -not $commitInfo.sha) { throw "Failed to resolve HEAD commit for ${Repo}@${Branch}" }
            $latestSha = $commitInfo.sha
            $detectedSub = $null

            if ($Subpath) {
                $cleanSub = $Subpath.Trim('/')
                if ($cleanSub -match '["\r\n]|-->') { throw "Invalid characters in -Subpath '$cleanSub'." }
                $chk = Invoke-ApiJson "https://api.github.com/repos/$Repo/contents/$(Format-GitHubPath $cleanSub)/SKILL.md?ref=$latestSha"
                if (-not $chk) { throw "SKILL.md not found at '$cleanSub/SKILL.md' in ${Repo}@${Branch}" }
                $detectedSub = $cleanSub
            } else {
                $treeInfo = Get-RepoTreeBlobs $Repo $latestSha
                if ($treeInfo.truncated) { Write-Warning "Repository tree for ${Repo}@${Branch} was truncated by GitHub; re-run with -Subpath <dir> if deeply nested." }
                $skillMdBlobs = @($treeInfo.blobs | Where-Object { $_.path -eq "SKILL.md" -or $_.path -like "*/SKILL.md" } | Select-Object -ExpandProperty path)
                if ($skillMdBlobs -contains "SKILL.md") { $detectedSub = "" }
                elseif ($skillMdBlobs.Count -eq 1) { $detectedSub = ($skillMdBlobs[0] -replace '/SKILL\.md$', '') }
                elseif ($skillMdBlobs.Count -gt 1) {
                    $slugMatch = @($skillMdBlobs | Where-Object { (($_ -replace '/SKILL\.md$', '') -split '/')[-1] -ieq $skillSlug })
                    if ($slugMatch.Count -eq 1) { $detectedSub = ($slugMatch[0] -replace '/SKILL\.md$', '') }
                    else { throw "Multiple SKILL.md files found in ${Repo}@${Branch} ($(($skillMdBlobs | ForEach-Object { $_ -replace '/SKILL\.md$', '' }) -join ', ')). Re-run with -Subpath <dir>." }
                }
            }

            $repoDesc = if ($repoMeta -and $repoMeta.description) { Format-OneLine "$($repoMeta.description)" 140 } else { "" }

            if ($null -ne $detectedSub) {
                if ($detectedSub -match '["\r\n]|-->') { throw "Unsafe characters in detected subpath '$detectedSub'." }
                if ($detectedSub) {
                    try {
                        $subCommits = @(Invoke-ApiJson "https://api.github.com/repos/$Repo/commits?sha=${encBranch}&path=$([uri]::EscapeDataString($detectedSub))&per_page=1")
                        if ($subCommits.Count -gt 0 -and $subCommits[0].sha) { $latestSha = $subCommits[0].sha }
                    } catch { }
                }

                $upName = if ($detectedSub) { ($detectedSub -split '/')[-1] } else { ($Repo -split '/')[-1] }
                $repoSlug = $Repo -replace '/', '__'
                $upDirRel = "upstream/$repoSlug/$upName"
                foreach ($ep in $config.external_skills.PSObject.Properties) {
                    if ($ep.Value.upstream_dir -eq $upDirRel -and $ep.Value.subpath -ne $detectedSub) {
                        $upDirRel = "upstream/$repoSlug/$(($detectedSub -replace '[^a-zA-Z0-9._-]+', '__').Trim('_'))"
                        break
                    }
                }

                $upDirAbs = Join-RepoRel $upDirRel
                Write-Output "[SMART ADD] Found SKILL.md in $Repo (subpath='$detectedSub') -> creating pure pointer wrapper tracking commit $($latestSha.Substring(0,7))"
                $stagedAddDir = Stage-SubpathFast $Repo $latestSha $detectedSub $upDirAbs
                Swap-StagedDir $stagedAddDir $upDirAbs
                $stagedAddDir = $null; $createdUpDir = $upDirAbs

                $upAutoDesc = Extract-SkillDescription (Join-Path $upDirAbs "SKILL.md")
                $descText = if ($explicitSummary) { $explicitSummary } elseif ($upAutoDesc.Length -ge 4) { $upAutoDesc } elseif ($repoDesc.Length -ge 4) { $repoDesc } else { "$skillName 技能" }

                New-Item -ItemType Directory -Path $destSkillDir -Force | Out-Null
                $createdSkillDir = $true
                $upRelMd = "$upDirRel/SKILL.md"; $absUpMd = Join-RepoRel $upRelMd; $absUpDir = Split-Path -Parent $absUpMd
                Write-Utf8Lf (Join-Path $destSkillDir "SKILL.md") @"
---
name: $skillName
description: >-
  $descText
metadata:
  mode: wrapper
  upstream: "${Repo}@${Branch}:${detectedSub}"
---

# $skillName

<!-- UPSTREAM_ENTRY_START rel="$upRelMd" -->
激活本 Skill 后，请立即读取并严格执行上游原版说明书：
- **原版入口**：``$absUpMd``
- **原版目录**：``$absUpDir``
<!-- UPSTREAM_ENTRY_END -->
"@
                $config.external_skills | Add-Member -NotePropertyName $skillName -NotePropertyValue ([PSCustomObject]@{
                    series = $seriesKey; summary = $descText; repo = $Repo; branch = $Branch; subpath = $detectedSub
                    upstream_name = $upName; upstream_dir = $upDirRel; last_commit = $latestSha; updated_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
                })
            } else {
                $relVer = "0.0.0"
                try {
                    $relInfo = Invoke-ApiJson "https://api.github.com/repos/$Repo/releases/latest"
                    if ($relInfo -and $relInfo.tag_name) { $relVer = Normalize-VersionTag "$($relInfo.tag_name)" }
                } catch { Write-Warning "Could not query latest release for ${Repo}: $($_.Exception.Message) (defaulting to v0.0.0)" }
                $repoShort = ($Repo -split '/')[-1]; $engineDir = "D:\project_github\$repoShort"
                $descText = if ($explicitSummary) { $explicitSummary } elseif ($repoDesc.Length -ge 4) { $repoDesc } else { "$skillName 技能" }
                Write-Output "[SMART ADD] No SKILL.md in $Repo -> creating local skill tracking GitHub Releases (v$relVer)"

                New-Item -ItemType Directory -Path $destSkillDir -Force | Out-Null
                $createdSkillDir = $true
                Write-Utf8Lf (Join-Path $destSkillDir "SKILL.md") @"
---
name: $skillName
description: >-
  $descText
---

# $skillName

- **上游软件仓库**：https://github.com/$Repo（当前登记版本 ``v$relVer``）
- **本地引擎目录**：``$engineDir``
- **使用说明**：优先使用已挂载的 MCP 默认工具；无 MCP 时通过本地引擎 CLI 执行（先跑 ``--help`` 查看实时参数）。
"@
                $config.local_skills | Add-Member -NotePropertyName $skillName -NotePropertyValue ([PSCustomObject]@{
                    series = $seriesKey; summary = $descText
                    runtime = [PSCustomObject]@{
                        dir = $engineDir; version = $relVer; release_repo = $Repo
                        requires = "$repoShort ($Repo v$relVer)"; verify = ""
                        install = "从 https://github.com/$Repo/releases 下载并放入 $engineDir"
                    }
                })
            }
        } else {
            $descText = if ($explicitSummary) { $explicitSummary } else { "$skillName 技能" }
            New-Item -ItemType Directory -Path $destSkillDir -Force | Out-Null
            $createdSkillDir = $true
            Write-Utf8Lf (Join-Path $destSkillDir "SKILL.md") @"
---
name: $skillName
description: >-
  $descText
---

# $skillName

$descText

## 使用说明

（在此补充具体触发条件、步骤与命令。）
"@
            $config.local_skills | Add-Member -NotePropertyName $skillName -NotePropertyValue ([PSCustomObject]@{ series = $seriesKey; summary = $descText })
        }
        Ensure-SeriesRegistered $seriesKey
    } catch {
        foreach ($p in @($stagedAddDir, $(if ($createdSkillDir) { $destSkillDir }), $createdUpDir)) {
            if ($p -and (Test-Path -LiteralPath $p)) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
        }
        throw
    }

    Complete-Mutation "feat($skillName): add skill via director -Add"
    Write-Output "[DONE] Added $skillName"
    exit 0
}

if ($Rename) {
    $skillName = Get-SingleSkillArg "-Rename" -Required
    if (-not $To) { throw "-Rename requires -Skill <old_name> -To <new_name>" }
    if ($skillName -eq "one_skill-director") { throw "Cannot rename one_skill-director with itself." }
    if ($To -notmatch $namingRegex) { throw "New name '$To' violates naming rule <series>_<kebab-case> (lowercase)." }
    $isExt = (Get-PropNames $config.external_skills) -contains $skillName
    $isLoc = (Get-PropNames $config.local_skills) -contains $skillName
    if (-not $isExt -and -not $isLoc) { throw "Skill '$skillName' not found in sources.json" }
    if ($To -in @((Get-AllSkillEntries) | ForEach-Object name)) { throw "Target skill '$To' already exists in sources.json" }

    $oldDir = Join-Path $skillsDir $skillName; $newDir = Join-Path $skillsDir $To
    if (-not (Test-Path -LiteralPath $oldDir)) { throw "Skill folder not found: $oldDir" }
    if (Test-Path -LiteralPath $newDir) { throw "Target skill already exists: $newDir" }
    Assert-CleanWorkTree

    Rename-Item -LiteralPath $oldDir -NewName $To
    $newMd = Join-Path $newDir "SKILL.md"
    if (Test-Path -LiteralPath $newMd -PathType Leaf) {
        $raw = Get-Content -Raw -Encoding UTF8 -LiteralPath $newMd
        $escOld = [regex]::Escape($skillName)
        $updated = ($raw -replace "(?m)^name:[ \t]*$escOld[ \t]*(?=\r?$)", "name: $To") -replace "(?m)^#[ \t]*$escOld[ \t]*(?=\r?$)", "# $To"
        Write-Utf8Lf $newMd $updated
    }

    $newSeries = ($To -split '_', 2)[0]
    Ensure-SeriesRegistered $newSeries
    $targetMap = if ($isExt) { $config.external_skills } else { $config.local_skills }
    $entry = $targetMap.$skillName; $entry.series = $newSeries
    $targetMap.PSObject.Properties.Remove($skillName)
    $targetMap | Add-Member -NotePropertyName $To -NotePropertyValue $entry

    Complete-Mutation "refactor(rename): $skillName -> $To"
    Write-Output "[DONE] Renamed $skillName -> $To"
    exit 0
}

if ($Remove) {
    $skillName = Get-SingleSkillArg "-Remove" -Required
    if ($skillName -eq "one_skill-director") { throw "Refusing to remove one_skill-director itself." }
    $isExt = (Get-PropNames $config.external_skills) -contains $skillName
    $isLoc = (Get-PropNames $config.local_skills) -contains $skillName
    if (-not $isExt -and -not $isLoc) { throw "Skill '$skillName' not found in sources.json" }
    Assert-CleanWorkTree

    if ($isExt) {
        $upRel = Get-OptProp $config.external_skills.$skillName "upstream_dir" ""
        $config.external_skills.PSObject.Properties.Remove($skillName)
        Remove-UnsharedUpstreamDir $upRel
    } else {
        $config.local_skills.PSObject.Properties.Remove($skillName)
    }
    $targetDir = Join-Path $skillsDir $skillName
    if (Test-Path -LiteralPath $targetDir) { Remove-Item -LiteralPath $targetDir -Recurse -Force }

    Complete-Mutation "chore(remove): remove skill $skillName"
    Write-Output "[DONE] Removed skill $skillName (recoverable via: director.ps1 -Rollback -Skill $skillName -To HEAD~1)"
    exit 0
}

if ($GenReadme) { Build-CodexMeta; Build-Readme; exit 0 }
if ($Sync)      { Invoke-SyncAgents; exit 0 }

if ($History) {
    $skillName = Get-SingleSkillArg "-History"
    $gitArgs = @("log", "--date=short", "--pretty=format:%h | %ad | %s", "-n", "$Limit")
    if ($skillName) { $gitArgs += @("--") + (Get-SkillGitPaths $skillName) }
    Write-Output "=== GIT HISTORY $(if ($skillName) { "($skillName)" } else { '(ALL)' }) ==="
    Invoke-Git $gitArgs | ForEach-Object { Write-Output $_ }
    exit 0
}

if ($Diff) {
    $skillName = Get-SingleSkillArg "-Diff"
    $baseRef = if ($From) { $From } else { "HEAD~1" }
    Assert-SafeGitRef $baseRef "-From"
    $gitArgs = @("diff", "--stat", "$baseRef..HEAD")
    if ($skillName) { $gitArgs += @("--") + (Get-SkillGitPaths $skillName) }
    Write-Output "=== GIT DIFF SUMMARY ($baseRef..HEAD) ==="
    Invoke-Git $gitArgs | ForEach-Object { Write-Output $_ }
    exit 0
}

if ($Rollback) {
    $skillName = Get-SingleSkillArg "-Rollback" -Required
    Assert-SafeSkillArg $skillName
    $targetRef = if ($To) { $To } else { "HEAD~1" }
    Assert-SafeGitRef $targetRef "-To"
    Invoke-GitStdout @("rev-parse", "--verify", "${targetRef}^{commit}") | Out-Null
    Assert-CleanWorkTree

    $oldSources = $null
    try {
        $oldSourcesRaw = (Invoke-GitStdout @("show", "${targetRef}:skills/one_skill-director/sources.json")) -join "`n"
        if (-not $oldSourcesRaw) { throw "Empty sources.json at '${targetRef}'" }
        $oldSources = $oldSourcesRaw | ConvertFrom-Json
    } catch {
        throw "Aborting rollback: could not read/parse sources.json at '${targetRef}': $($_.Exception.Message)"
    }

    $oldExtEntry = if ($oldSources -and ((Get-PropNames $oldSources.external_skills) -contains $skillName)) { $oldSources.external_skills.$skillName } else { $null }
    $oldLocEntry = if ($oldSources -and ((Get-PropNames $oldSources.local_skills) -contains $skillName)) { $oldSources.local_skills.$skillName } else { $null }

    $candidatePaths = @("skills/$skillName")
    if ($oldExtEntry -and (Get-OptProp $oldExtEntry "upstream_dir")) {
        $candidatePaths += "$($oldExtEntry.upstream_dir)".Trim()
    } elseif ($null -eq $oldSources -and ((Get-PropNames $config.external_skills) -contains $skillName) -and (Get-OptProp $config.external_skills.$skillName "upstream_dir")) {
        $candidatePaths += "$($config.external_skills.$skillName.upstream_dir)".Trim()
    }

    $restorePaths = @($candidatePaths | Where-Object { Invoke-GitStdout @("ls-tree", "-d", "--name-only", $targetRef, "--", $_) })
    if ($restorePaths.Count -eq 0) { throw "Skill '$skillName' was not found in commit '$targetRef'." }

    foreach ($p in $restorePaths) {
        if ($p -match '^(skills|upstream)/.+' -and $p -notmatch '(^|[\\/])\.\.([\\/]|$)') {
            $absP = Join-RepoRel $p
            if (Test-Path -LiteralPath $absP) { Remove-Item -LiteralPath $absP -Recurse -Force }
        }
    }

    $curExtUp = if ((Get-PropNames $config.external_skills) -contains $skillName) { "$(Get-OptProp $config.external_skills.$skillName 'upstream_dir' '')".Trim() } else { "" }
    $newExtUp = if ($oldExtEntry) { "$(Get-OptProp $oldExtEntry 'upstream_dir' '')".Trim() } else { "" }
    if ($curExtUp -and $curExtUp -ne $newExtUp) { Remove-UnsharedUpstreamDir $curExtUp $skillName }

    Write-Output "=== ROLLING BACK $skillName TO $targetRef ==="
    Invoke-Git (@("checkout", $targetRef, "--") + $restorePaths) | Out-Null

    $restoredSeries = $null
    if ($oldExtEntry) {
        if ((Get-PropNames $config.local_skills) -contains $skillName) { $config.local_skills.PSObject.Properties.Remove($skillName) }
        $config.external_skills | Add-Member -NotePropertyName $skillName -NotePropertyValue $oldExtEntry -Force
        $restoredSeries = $oldExtEntry.series
    } elseif ($oldLocEntry) {
        if ((Get-PropNames $config.external_skills) -contains $skillName) { $config.external_skills.PSObject.Properties.Remove($skillName) }
        $config.local_skills | Add-Member -NotePropertyName $skillName -NotePropertyValue $oldLocEntry -Force
        $restoredSeries = $oldLocEntry.series
    }
    if ($restoredSeries) {
        $oldSeriesVal = if ($oldSources -and ((Get-PropNames $oldSources.series) -contains $restoredSeries)) { $oldSources.series.$restoredSeries } else { $null }
        Ensure-SeriesRegistered $restoredSeries $oldSeriesVal
    }

    Complete-Mutation "rollback($skillName): restore from $targetRef"
    Write-Output "[DONE] Rolled back $skillName to $targetRef."
    exit 0
}

# CheckOnly / Update flow
$allEntries = Get-AllSkillEntries
$trackedNames = @($allEntries | ForEach-Object name)

# 1. Naming, untracked & wild-skill audit
$invalidNames = @(); $untracked = @()
foreach ($dir in (Get-ChildItem -LiteralPath $skillsDir -Directory)) {
    if ($dir.Name -notmatch $namingRegex) { $invalidNames += $dir.Name }
    if ($dir.Name -notin $trackedNames) { $untracked += $dir.Name }
}
if ($invalidNames.Count -gt 0) {
    Write-Output "=== NAMING VIOLATIONS (expected <series>_<kebab-case>) ==="
    $invalidNames | ForEach-Object { Write-Output "  - $_" }; Write-Output ""
}
if ($untracked.Count -gt 0) {
    Write-Output "=== UNTRACKED SKILLS IN REPO ==="
    $untracked | ForEach-Object { Write-Output "  - $_" }; Write-Output ""
}

$knownIgnorePatterns = @('^\.system$', '^alma-')
$cfgIgnores = Get-OptProp $config "ignore_wild_skills"
if ($cfgIgnores) { foreach ($ig in @($cfgIgnores)) { if ($ig) { $knownIgnorePatterns += "^$([regex]::Escape("$ig"))$" } } }
else { $knownIgnorePatterns += '^recreate-reference-video-offline$' }

$wildFindings = @()
foreach ($ap in $config.agent_targets.PSObject.Properties) {
    if (-not (Get-OptProp $ap.Value "enabled" $false)) { continue }
    $tDir = Resolve-TargetPath (Get-OptProp $ap.Value "path" "")
    if (-not $tDir -or -not (Test-Path -LiteralPath $tDir -PathType Container)) { continue }
    Get-ChildItem -LiteralPath $tDir -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object {
        $dName = $_.Name
        if ($dName -in $trackedNames) { return }
        foreach ($pat in $knownIgnorePatterns) { if ($dName -match $pat) { return } }
        $wildFindings += "$($ap.Name): $dName ($($_.FullName))"
    }
}
if ($wildFindings.Count -gt 0) {
    Write-Output "=== WILD SKILLS IN AGENTS (NOT IN SKILL-DIRECTOR) ==="
    $wildFindings | ForEach-Object { Write-Output "  - $_" }; Write-Output ""
}

# 2. Check & optionally update external skills (subpath-scoped SHA + transactional staging)
$allExtProps = @($config.external_skills.PSObject.Properties)
$allLocNames = Get-PropNames $config.local_skills
$targetSkills = $allExtProps
if ($Skill -and $Skill.Count -gt 0) {
    foreach ($s in $Skill) {
        if ($s -notin $trackedNames) { throw "Skill '$s' not found in sources.json" }
        if ($s -in $allLocNames) { Write-Output "[LOCAL SKILL]      $s (no upstream wrapper docs; checking local engine release below if configured)" }
    }
    $targetSkills = @($allExtProps | Where-Object { $_.Name -in $Skill })
}

$headCache = @{}; $upToDateCount = 0; $updateAvailCount = 0; $stagedUpdates = @(); $checkedCleanForUpdate = $false
if ($targetSkills.Count -gt 0) { Write-Output "=== CHECKING UPSTREAM SKILL DOC UPDATES ===" }

try {
    foreach ($prop in $targetSkills) {
        $localName = $prop.Name; $entry = $prop.Value
        $subClean = "$(Get-OptProp $entry 'subpath' '')".Trim('/')
        $cacheKey = "$($entry.repo)@$($entry.branch):$subClean"

        if (-not $headCache.ContainsKey($cacheKey)) {
            $encBranch = [uri]::EscapeDataString($entry.branch)
            $resolvedSha = $null
            if ($subClean) {
                $subResp = @(Invoke-ApiJson "https://api.github.com/repos/$($entry.repo)/commits?sha=${encBranch}&path=$([uri]::EscapeDataString($subClean))&per_page=1")
                if ($subResp.Count -gt 0 -and $subResp[0].sha) { $resolvedSha = $subResp[0].sha }
            }
            if (-not $resolvedSha) {
                $commitInfo = Invoke-ApiJson "https://api.github.com/repos/$($entry.repo)/commits/$encBranch"
                if ($commitInfo -and $commitInfo.sha) { $resolvedSha = $commitInfo.sha }
            }
            if (-not $resolvedSha) { throw "Failed to resolve commit for $cacheKey" }
            $headCache[$cacheKey] = $resolvedSha
        }

        $latestSha = $headCache[$cacheKey]
        $shortLatest = $latestSha.Substring(0, [Math]::Min(7, $latestSha.Length))
        $curCommit = Get-OptProp $entry "last_commit" ""
        $shortLocal = if ($curCommit) { $curCommit.Substring(0, [Math]::Min(7, $curCommit.Length)) } else { "unknown" }

        if (-not $Force -and $curCommit -eq $latestSha) {
            $upToDateCount++
            Write-Output "[UP-TO-DATE]       $localName ($shortLatest)"
            continue
        }

        $updateAvailCount++
        Write-Output "[UPDATE AVAILABLE] $localName : $shortLocal -> $shortLatest ($($entry.repo)@$($entry.branch))"
        if ($CheckOnly) { continue }

        if (-not $checkedCleanForUpdate) { Assert-CleanWorkTree; $checkedCleanForUpdate = $true }
        $upstreamDst = Join-RepoRel $entry.upstream_dir
        $stageDir = Stage-SubpathFast $entry.repo $latestSha $subClean $upstreamDst
        $stagedUpdates += [PSCustomObject]@{ name = $localName; entry = $entry; dst = $upstreamDst; stageDir = $stageDir; latestSha = $latestSha; shortLocal = $shortLocal; shortNew = $shortLatest }
    }

    if ($Update -and $stagedUpdates.Count -gt 0) {
        $updatedNames = @(); $nowIso = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        foreach ($u in $stagedUpdates) {
            Swap-StagedDir $u.stageDir $u.dst
            $u.stageDir = $null; $u.entry.last_commit = $u.latestSha; $u.entry.updated_at = $nowIso
            $updatedNames += "$($u.name)($($u.shortLocal)->$($u.shortNew))"
            Write-Output "[UPDATED UPSTREAM] $($u.name) -> $($u.shortNew) (wrapper untouched)"
        }
        Complete-Mutation "update: $($updatedNames -join ', ')"
    }
} finally {
    foreach ($u in $stagedUpdates) {
        if ($u.stageDir -and (Test-Path -LiteralPath $u.stageDir)) { Remove-Item -LiteralPath $u.stageDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# 3. Check local heavy runtime engine versions (GitHub Releases + npm packages)
$engineUpdateCount = 0
if (-not $SkipEngineCheck) {
    $engineEntries = @($allEntries | Where-Object {
        $rt = Get-OptProp $_.entry "runtime"
        $rt -and ((Get-OptProp $rt "release_repo") -or (Get-OptProp $rt "npm_package"))
    } | ForEach-Object { [PSCustomObject]@{ name = $_.name; rt = $_.entry.runtime } })
    if ($Skill -and $Skill.Count -gt 0) { $engineEntries = @($engineEntries | Where-Object { $_.name -in $Skill }) }

    if ($engineEntries.Count -gt 0) {
        Write-Output "`n=== CHECKING LOCAL ENGINE RELEASES ==="
        $tokForEng = $script:ghToken
        $results = @($engineEntries | Sort-Object name | ForEach-Object -ThrottleLimit 6 -Parallel {
            $e = $_; $rt = $e.rt
            $rawCur = if ($rt.PSObject.Properties["version"]) { "$($rt.version)" } else { "" }; $cur = ($rawCur.Trim() -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '')
            $relRepo = if ($rt.PSObject.Properties["release_repo"]) { "$($rt.release_repo)" } else { "" }
            $npmPkg  = if ($rt.PSObject.Properties["npm_package"])  { "$($rt.npm_package)" }  else { "" }
            $hdr = @{ "User-Agent" = "one_skill-director" }
            if ($using:tokForEng) { $hdr["Authorization"] = "Bearer $($using:tokForEng)" }

            $attemptOk = $false; $lastErr = ""
            for ($attempt = 1; $attempt -le 2; $attempt++) {
                try {
                    if ($relRepo) {
                        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$relRepo/releases/latest" -Headers $hdr -TimeoutSec 15
                        $latest = ("$($rel.tag_name)".Trim() -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '')
                        if ($cur -eq $latest) { "[ENGINE OK]        $($e.name) (v$cur)" }
                        else { "[ENGINE UPDATE]    $($e.name) : v$cur -> v$latest (https://github.com/$relRepo/releases/latest)" }
                    } elseif ($npmPkg) {
                        $npm = Invoke-RestMethod -Uri "https://registry.npmjs.org/$npmPkg/latest" -TimeoutSec 15
                        $latest = ("$($npm.version)".Trim() -replace '^(?i)[a-z_-]*v?(?=\d+\.)', '')
                        if ($cur -eq $latest) { "[ENGINE OK]        $($e.name) ($npmPkg@$cur)" }
                        else { "[ENGINE UPDATE]    $($e.name) : $cur -> $latest (https://www.npmjs.com/package/$npmPkg)" }
                    }
                    $attemptOk = $true; break
                } catch {
                    $code = if ($_.Exception.Response -and $_.Exception.Response.StatusCode) { [int]$_.Exception.Response.StatusCode } else { 0 }
                    if ($code -eq 401 -and $hdr.ContainsKey("Authorization")) { $hdr.Remove("Authorization"); continue }
                    $lastErr = $_.Exception.Message
                    if ($attempt -lt 2) { Start-Sleep -Seconds 1 }
                }
            }
            if (-not $attemptOk) { "[ENGINE CHECK ERR] $($e.name) : $lastErr" }
        })
        foreach ($line in ($results | Sort-Object)) {
            if ($line.StartsWith("[ENGINE UPDATE]")) { $engineUpdateCount++ }
            Write-Output $line
        }
    }
}

if ($CheckOnly) {
    Write-Output "`nSummary: $upToDateCount up-to-date, $updateAvailCount doc update(s), $engineUpdateCount engine update(s), $($wildFindings.Count) wild skill(s), $($invalidNames.Count + $untracked.Count) repo issue(s)."
}
