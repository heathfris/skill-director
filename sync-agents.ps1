param(
    [string[]]$Agents,
    [switch]$PruneLegacyOneUpdate,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$repoRoot = $PSScriptRoot
$skillsDir = Join-Path $repoRoot "skills"
$sourcesPath = Join-Path $skillsDir "one_skill-director\sources.json"

if (-not (Test-Path $sourcesPath)) {
    throw "Missing sources.json at $sourcesPath"
}

$config = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json

# 1. Rewrite wrapper upstream entry paths to current repo root (cross-machine portability)
$rewrittenCount = 0
$wrapperPattern = '(?s)<!-- UPSTREAM_ENTRY_START rel="([^"]+)" -->.*?<!-- UPSTREAM_ENTRY_END -->'
Get-ChildItem -Path $skillsDir -Directory | ForEach-Object {
    $skillMd = Join-Path $_.FullName "SKILL.md"
    if (-not (Test-Path $skillMd)) { return }
    $raw = Get-Content -Raw -Encoding UTF8 $skillMd
    if ($raw -match $wrapperPattern) {
        $rel = $Matches[1]
        $absFile = Join-Path $repoRoot ($rel -replace '/', '\')
        $absDir = Split-Path -Parent $absFile
        $replacement = @"
<!-- UPSTREAM_ENTRY_START rel="$rel" -->
激活本 Skill 后，请立即读取并严格执行上游原版说明书：
- **原版入口**：``$absFile``
- **原版目录**：``$absDir``
<!-- UPSTREAM_ENTRY_END -->
"@
        $updated = [regex]::Replace($raw, $wrapperPattern, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $replacement })
        if ($updated -ne $raw) {
            if (-not $DryRun) {
                [System.IO.File]::WriteAllText($skillMd, $updated, $utf8NoBom)
            }
            $rewrittenCount++
        }
    }
}
if ($rewrittenCount -gt 0) {
    Write-Output "[PATHS] Updated $rewrittenCount wrapper upstream path(s) to $repoRoot"
}

# 2. Collect managed skill directories from repo/skills
$managedSkills = Get-ChildItem -Path $skillsDir -Directory | Select-Object -ExpandProperty Name | Sort-Object

function Remove-DirOrJunction {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        # Safe junction removal: NEVER deletes target contents!
        cmd /c rmdir "`"$Path`"" | Out-Null
    } else {
        Remove-Item -LiteralPath $Path -Recurse -Force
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
    $expanded = [Environment]::ExpandEnvironmentVariables($expanded)
    return $expanded
}

# 3. Sync to each enabled Agent target
Write-Output "=== SYNCING SKILLS TO AGENTS ==="
foreach ($prop in $config.agent_targets.PSObject.Properties) {
    $agentName = $prop.Name
    $target = $prop.Value

    if ($Agents -and ($Agents -notcontains $agentName)) { continue }
    if (-not $target.enabled) {
        Write-Output "[SKIP] $agentName (disabled)"
        continue
    }

    $targetDir = Resolve-TargetPath -RawPath $target.path
    $mode = if ($target.mode) { $target.mode } else { "junction" }
    $parentDir = Split-Path -Parent $targetDir

    if (-not (Test-Path $parentDir)) {
        Write-Output "[SKIP] $agentName (parent missing: $parentDir)"
        continue
    }
    if (-not (Test-Path $targetDir)) {
        if (-not $DryRun) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
    }

    $manifestPath = Join-Path $targetDir ".skill-director-managed.json"
    $prevManaged = @()
    if (Test-Path $manifestPath) {
        try {
            $prevJson = Get-Content -Raw -Encoding UTF8 $manifestPath | ConvertFrom-Json
            if ($prevJson.managed) { $prevManaged = @($prevJson.managed) }
        } catch {
            $prevManaged = @()
        }
    }

    # Prune previously managed skills that were deleted/renamed from repo
    foreach ($oldName in $prevManaged) {
        if ($managedSkills -notcontains $oldName) {
            $stalePath = Join-Path $targetDir $oldName
            if (Test-Path -LiteralPath $stalePath) {
                Write-Output "  [$agentName] PRUNE stale: $oldName"
                if (-not $DryRun) { Remove-DirOrJunction -Path $stalePath }
            }
        }
    }

    # Optional one-time cleanup of legacy one_update
    if ($PruneLegacyOneUpdate) {
        $legacyPath = Join-Path $targetDir "one_update"
        if (Test-Path -LiteralPath $legacyPath) {
            Write-Output "  [$agentName] REMOVE legacy: one_update"
            if (-not $DryRun) { Remove-DirOrJunction -Path $legacyPath }
        }
    }

    # Link or copy each managed skill
    $synced = 0
    foreach ($name in $managedSkills) {
        $srcPath = Join-Path $skillsDir $name
        $dstPath = Join-Path $targetDir $name

        if ($mode -eq "junction") {
            $needsCreate = $true
            if (Test-Path -LiteralPath $dstPath) {
                $existing = Get-Item -LiteralPath $dstPath -Force
                $isReparse = ($existing.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
                $currentTarget = if ($isReparse -and $existing.Target) { ($existing.Target | Select-Object -First 1) } else { "" }
                if ($isReparse -and ($currentTarget.TrimEnd('\') -ieq $srcPath.TrimEnd('\'))) {
                    $needsCreate = $false
                } else {
                    if (-not $DryRun) { Remove-DirOrJunction -Path $dstPath }
                }
            }
            if ($needsCreate) {
                if (-not $DryRun) {
                    $out = cmd /c mklink /J "`"$dstPath`"" "`"$srcPath`"" 2>&1
                    if ($LASTEXITCODE -ne 0) {
                        throw "Failed to create junction $dstPath -> $srcPath : $out"
                    }
                }
            }
            $synced++
        } elseif ($mode -eq "copy") {
            if (-not $DryRun) {
                if (Test-Path -LiteralPath $dstPath) { Remove-DirOrJunction -Path $dstPath }
                Copy-Item -Recurse -Force $srcPath $dstPath
            }
            $synced++
        } else {
            throw "Unsupported sync mode '$mode' for agent '$agentName'"
        }
    }

    if (-not $DryRun) {
        $manifestObj = [ordered]@{
            repo_root = $repoRoot
            synced_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
            mode      = $mode
            managed   = @($managedSkills)
        }
        [System.IO.File]::WriteAllText($manifestPath, ($manifestObj | ConvertTo-Json -Depth 5), $utf8NoBom)
    }

    Write-Output "[OK] $agentName ($mode): $synced skill(s) -> $targetDir"
}
