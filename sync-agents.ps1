#Requires -Version 7.0
param(
    [string[]]$Agents,
    [switch]$DryRun,
    [switch]$ForceOverwrite
)

$ErrorActionPreference = "Stop"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

function Join-RelPath {
    param([string]$Base, [string]$Rel)
    $parts = @($Rel -split '[/\\]' | Where-Object { $_ -ne '' })
    $cur = $Base
    foreach ($p in $parts) {
        $cur = [System.IO.Path]::Combine($cur, $p)
    }
    return $cur
}

function Get-PathItemNoFollow {
    param([string]$Path)
    return Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
}

function Test-IsLink {
    param([System.IO.FileSystemInfo]$Item)
    return ($null -ne $Item) -and ($Item.LinkType -in @('Junction', 'SymbolicLink'))
}

function Normalize-LinkTarget {
    param([string]$Target)
    if ([string]::IsNullOrWhiteSpace($Target)) { return "" }
    $t = $Target
    if ($t.StartsWith('\\?\UNC\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $t = '\\' + $t.Substring(8)
    } elseif ($t.StartsWith('\\?\') -or $t.StartsWith('\??\')) {
        $t = $t.Substring(4)
    }
    return $t.TrimEnd('\', '/')
}

function Remove-DirOrLink {
    param([string]$Path)
    $item = Get-PathItemNoFollow -Path $Path
    if (-not $item) { return }
    if (Test-IsLink $item) {
        if ($item.PSIsContainer) {
            [System.IO.Directory]::Delete($Path, $false)
        } else {
            [System.IO.File]::Delete($Path)
        }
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
    } elseif ($expanded -match '^~[/\\](.*)$') {
        $expanded = Join-RelPath -Base $HOME -Rel $Matches[1]
    }
    $expanded = [Environment]::ExpandEnvironmentVariables($expanded)
    return $expanded
}

function Get-DirSignature {
    param([string]$Dir)
    $baseLen = $Dir.TrimEnd('\', '/').Length + 1
    $files = Get-ChildItem -LiteralPath $Dir -Recurse -File -Force | Sort-Object FullName
    $entries = foreach ($f in $files) {
        $rel = $f.FullName.Substring($baseLen).Replace('\', '/')
        $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        "$rel|$($f.Length)|$hash"
    }
    return ($entries -join "`n")
}

function Test-DirContentEqual {
    param([string]$SrcDir, [string]$DstDir)
    $dstItem = Get-PathItemNoFollow -Path $DstDir
    if (-not $dstItem -or -not $dstItem.PSIsContainer -or (Test-IsLink $dstItem)) {
        return $false
    }
    return (Get-DirSignature -Dir $SrcDir) -ceq (Get-DirSignature -Dir $DstDir)
}

function Copy-DirAtomic {
    param([string]$SrcDir, [string]$DstDir)
    $parent = Split-Path -Parent $DstDir
    $leaf = Split-Path -Leaf $DstDir
    $tag = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $tmpDir = Join-Path $parent ".tmp_${leaf}_${tag}"
    $bakDir = Join-Path $parent ".bak_${leaf}_${tag}"
    $movedOld = $false

    try {
        Copy-Item -LiteralPath $SrcDir -Destination $tmpDir -Recurse -Force
        $existing = Get-PathItemNoFollow -Path $DstDir
        if ($existing) {
            if (Test-IsLink $existing) {
                Remove-DirOrLink -Path $DstDir
            } else {
                Move-Item -LiteralPath $DstDir -Destination $bakDir -Force
                $movedOld = $true
            }
        }
        Move-Item -LiteralPath $tmpDir -Destination $DstDir -Force
        if ($movedOld) {
            try {
                Remove-Item -LiteralPath $bakDir -Recurse -Force
            } catch {
                Write-Warning "Could not remove backup dir '$bakDir': $($_.Exception.Message)"
            }
        }
    } catch {
        if (Get-PathItemNoFollow -Path $tmpDir) {
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($movedOld -and -not (Get-PathItemNoFollow -Path $DstDir) -and (Get-PathItemNoFollow -Path $bakDir)) {
            Move-Item -LiteralPath $bakDir -Destination $DstDir -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

$repoRoot = $PSScriptRoot
$skillsDir = Join-Path $repoRoot "skills"
$sourcesPath = Join-Path $skillsDir "one_skill-director" "sources.json"

if (-not (Test-Path -LiteralPath $sourcesPath -PathType Leaf)) {
    throw "Missing sources.json at $sourcesPath"
}

$config = Get-Content -Raw -Encoding UTF8 -LiteralPath $sourcesPath | ConvertFrom-Json

$knownAgents = @($config.agent_targets.PSObject.Properties | ForEach-Object Name)
if ($Agents) {
    $unknownAgents = @($Agents | Where-Object { $knownAgents -notcontains $_ })
    if ($unknownAgents.Count -gt 0) {
        throw "Unknown agent target(s): $($unknownAgents -join ', '). Valid targets: $($knownAgents -join ', ')"
    }
}

# 1. Rewrite wrapper upstream entry paths to current repo root (cross-machine portability)
$rewrittenCount = 0
$wrapperPattern = '(?s)<!-- UPSTREAM_ENTRY_START rel="([^"]+)" -->.*?<!-- UPSTREAM_ENTRY_END -->'
Get-ChildItem -LiteralPath $skillsDir -Directory | ForEach-Object {
    $skillName = $_.Name
    $skillMd = Join-Path $_.FullName "SKILL.md"
    if (-not (Test-Path -LiteralPath $skillMd -PathType Leaf)) { return }
    $raw = Get-Content -Raw -Encoding UTF8 -LiteralPath $skillMd
    if ($raw -notmatch $wrapperPattern) { return }

    $updated = [regex]::Replace($raw, $wrapperPattern, [System.Text.RegularExpressions.MatchEvaluator]{
        param($m)
        $rel = $m.Groups[1].Value
        $absFile = Join-RelPath -Base $repoRoot -Rel $rel
        if (-not (Test-Path -LiteralPath $absFile -PathType Leaf)) {
            Write-Warning "[$skillName] Wrapper references missing upstream entry: $absFile (skipped rewrite)"
            return $m.Value
        }
        $absDir = Split-Path -Parent $absFile
        return (
            "<!-- UPSTREAM_ENTRY_START rel=`"$rel`" -->`n" +
            "激活本 Skill 后，请立即读取并严格执行上游原版说明书：`n" +
            "- **原版入口**：``$absFile```n" +
            "- **原版目录**：``$absDir```n" +
            "<!-- UPSTREAM_ENTRY_END -->"
        )
    })

    if ($updated -cne $raw) {
        if (-not $DryRun) {
            [System.IO.File]::WriteAllText($skillMd, $updated, $utf8NoBom)
        }
        $rewrittenCount++
    }
}
if ($rewrittenCount -gt 0) {
    if ($DryRun) {
        Write-Output "[DRY-RUN][PATHS] Would update $rewrittenCount wrapper upstream path(s) to $repoRoot"
    } else {
        Write-Output "[PATHS] Updated $rewrittenCount wrapper upstream path(s) to $repoRoot"
    }
}

# 2. Collect managed skill directories from repo/skills
$managedSkills = @(Get-ChildItem -LiteralPath $skillsDir -Directory | Select-Object -ExpandProperty Name | Sort-Object)
$normSkillsRoot = (Normalize-LinkTarget $skillsDir) + [System.IO.Path]::DirectorySeparatorChar

# 3. Sync to each enabled Agent target
Write-Output "=== SYNCING SKILLS TO AGENTS ==="
$failedAgents = [System.Collections.Generic.List[string]]::new()

foreach ($prop in $config.agent_targets.PSObject.Properties) {
    $agentName = $prop.Name
    $target = $prop.Value

    if ($Agents -and ($Agents -notcontains $agentName)) { continue }
    if (-not $target.enabled) {
        Write-Output "[SKIP] $agentName (disabled)"
        continue
    }

    try {
        $targetDir = Resolve-TargetPath -RawPath $target.path
        $mode = if ($target.mode) { $target.mode } else { "junction" }
        $parentDir = Split-Path -Parent $targetDir

        if (-not $parentDir -or -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
            Write-Output "[SKIP] $agentName (parent missing: $parentDir)"
            continue
        }
        if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) {
            if (-not $DryRun) {
                New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
            }
        }

        $manifestPath = Join-Path $targetDir ".skill-director-managed.json"
        $prevManaged = @()
        $manifestCorrupt = $false
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
            try {
                $prevJson = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifestPath | ConvertFrom-Json
                if ($prevJson.managed) { $prevManaged = @($prevJson.managed) }
            } catch {
                $manifestCorrupt = $true
                Write-Warning "[$agentName] Corrupt manifest at $manifestPath ($($_.Exception.Message)); skipping stale prune and manifest overwrite."
            }
        }

        # Prune previously managed skills that were deleted/renamed from repo
        if (-not $manifestCorrupt) {
            foreach ($oldName in $prevManaged) {
                if ($managedSkills -notcontains $oldName) {
                    $stalePath = Join-Path $targetDir $oldName
                    if (Get-PathItemNoFollow -Path $stalePath) {
                        if ($DryRun) {
                            Write-Output "  [$agentName] [DRY-RUN] Would prune stale: $oldName"
                        } else {
                            Write-Output "  [$agentName] PRUNE stale: $oldName"
                            Remove-DirOrLink -Path $stalePath
                        }
                    }
                }
            }
        }

        # Link or copy each managed skill
        $updatedCount = 0
        $unchangedCount = 0
        $skippedCount = 0
        $effectiveManaged = [System.Collections.Generic.List[string]]::new()

        foreach ($name in $managedSkills) {
            $srcPath = Join-Path $skillsDir $name
            $dstPath = Join-Path $targetDir $name
            $existing = Get-PathItemNoFollow -Path $dstPath

            $isPrevManaged = $prevManaged -contains $name
            $existingTargetNorm = if (Test-IsLink $existing) {
                Normalize-LinkTarget ($existing.Target | Select-Object -First 1)
            } else { "" }
            $isRepoLink = (Test-IsLink $existing) -and (
                $existingTargetNorm.StartsWith($normSkillsRoot, [System.StringComparison]::OrdinalIgnoreCase)
            )

            if ($existing -and (-not $isPrevManaged) -and (-not $isRepoLink) -and (-not $ForceOverwrite)) {
                Write-Warning "[$agentName] Skipping colliding unmanaged skill '$name' at $dstPath (pass -ForceOverwrite to replace)"
                $skippedCount++
                continue
            }

            if ($mode -eq "junction") {
                $srcNorm = Normalize-LinkTarget $srcPath
                $sameTarget = (Test-IsLink $existing) -and (
                    [string]::Equals($existingTargetNorm, $srcNorm, [System.StringComparison]::OrdinalIgnoreCase)
                )
                if ($sameTarget) {
                    $unchangedCount++
                } else {
                    if (-not $DryRun) {
                        if ($existing) { Remove-DirOrLink -Path $dstPath }
                        $linkType = if ($IsWindows) { "Junction" } else { "SymbolicLink" }
                        New-Item -ItemType $linkType -Path $dstPath -Target $srcPath | Out-Null
                    }
                    $updatedCount++
                }
                $effectiveManaged.Add($name)
            } elseif ($mode -eq "copy") {
                if (Test-DirContentEqual -SrcDir $srcPath -DstDir $dstPath) {
                    $unchangedCount++
                } else {
                    if (-not $DryRun) {
                        Copy-DirAtomic -SrcDir $srcPath -DstDir $dstPath
                    }
                    $updatedCount++
                }
                $effectiveManaged.Add($name)
            } else {
                throw "Unsupported sync mode '$mode' for agent '$agentName'"
            }
        }

        if (-not $DryRun -and -not $manifestCorrupt) {
            $manifestObj = [ordered]@{
                repo_root = $repoRoot
                synced_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
                mode      = $mode
                managed   = @($effectiveManaged)
            }
            $manifestJson = (($manifestObj | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n"
            [System.IO.File]::WriteAllText($manifestPath, $manifestJson, $utf8NoBom)
        }

        $skipSuffix = if ($skippedCount -gt 0) { ", $skippedCount skipped" } else { "" }
        if ($DryRun) {
            Write-Output "[DRY-RUN] $agentName ($mode): $updatedCount to update, $unchangedCount unchanged$skipSuffix -> $targetDir"
        } else {
            Write-Output "[OK] $agentName ($mode): $updatedCount updated, $unchangedCount unchanged$skipSuffix -> $targetDir"
        }
    } catch {
        $failedAgents.Add($agentName)
        Write-Error "[$agentName] Sync failed: $($_.Exception.Message)" -ErrorAction Continue
    }
}

if ($failedAgents.Count -gt 0) {
    throw "Sync failed for agent(s): $($failedAgents -join ', ')"
}
