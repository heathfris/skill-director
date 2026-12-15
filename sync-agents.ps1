#Requires -Version 7.0
param(
    [string[]]$Agents,
    [switch]$DryRun,
    [switch]$ForceOverwrite,
    [switch]$CreateParents
)

$ErrorActionPreference = "Stop"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

function Get-OptProp {
    param($Obj, [string]$Name, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -eq $p) { return $Default }
    return $p.Value
}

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
    $items = Get-ChildItem -LiteralPath $Dir -Recurse -Force | Sort-Object FullName
    $entries = foreach ($it in $items) {
        $rel = $it.FullName.Substring($baseLen).Replace('\', '/')
        if ($it.PSIsContainer) {
            "D|$rel"
        } else {
            $hash = (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash
            "F|$rel|$($it.Length)|$hash"
        }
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

function Write-ManagedManifest {
    param(
        [string]$Path,
        [string]$RepoRoot,
        [string]$Mode,
        [string[]]$Managed
    )
    $manifestObj = [ordered]@{
        repo_root = $RepoRoot
        synced_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        mode      = $Mode
        managed   = @($Managed)
    }
    $manifestJson = (($manifestObj | ConvertTo-Json -Depth 5) -replace "`r`n", "`n") + "`n"
    [System.IO.File]::WriteAllText($Path, $manifestJson, $utf8NoBom)
}

$repoRoot = $PSScriptRoot
$skillsDir = Join-Path $repoRoot "skills"
$sourcesPath = Join-Path $skillsDir "one_skill-director" "sources.json"

if (-not (Test-Path -LiteralPath $sourcesPath -PathType Leaf)) {
    throw "Missing sources.json at $sourcesPath"
}

$config = Get-Content -Raw -Encoding UTF8 -LiteralPath $sourcesPath | ConvertFrom-Json
$agentTargets = Get-OptProp $config "agent_targets"
if ($null -eq $agentTargets) {
    throw "Missing 'agent_targets' in $sourcesPath"
}

$knownAgents = @($agentTargets.PSObject.Properties | ForEach-Object Name)
if ($Agents) {
    $Agents = @($Agents | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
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
            $normUpdated = ($updated -replace "`r`n", "`n" -replace "`r", "`n")
            [System.IO.File]::WriteAllText($skillMd, $normUpdated, $utf8NoBom)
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
$skillNameRx = '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$'
$managedSkills = @(Get-ChildItem -LiteralPath $skillsDir -Directory | Select-Object -ExpandProperty Name | Sort-Object)
$normSkillsRoot = (Normalize-LinkTarget $skillsDir) + [System.IO.Path]::DirectorySeparatorChar

# 3. Sync to each enabled Agent target
Write-Output "=== SYNCING SKILLS TO AGENTS ==="
$failedAgents = [System.Collections.Generic.List[string]]::new()

foreach ($prop in $agentTargets.PSObject.Properties) {
    $agentName = $prop.Name
    $target = $prop.Value

    if ($Agents -and ($Agents -notcontains $agentName)) { continue }
    $isEnabled = [bool](Get-OptProp $target "enabled" $false)
    if (-not $isEnabled) {
        Write-Output "[SKIP] $agentName (disabled)"
        continue
    }

    $manifestPath = ""
    $manifestCorrupt = $false
    $prevManaged = @()
    $effectiveManaged = [System.Collections.Generic.List[string]]::new()
    $syncLoopEntered = $false
    $syncCompleted = $false
    $targetDir = ""
    $mode = "junction"

    try {
        $rawTargetPath = Get-OptProp $target "path" ""
        $targetDir = Resolve-TargetPath -RawPath "$rawTargetPath"
        $cfgMode = Get-OptProp $target "mode" ""
        $mode = if ($cfgMode) { "$cfgMode" } else { "junction" }
        $parentDir = if ($targetDir) { Split-Path -Parent $targetDir } else { "" }

        if (-not $parentDir) {
            Write-Output "[SKIP] $agentName (invalid target path: $targetDir)"
            continue
        }
        if (-not (Test-Path -LiteralPath $parentDir -PathType Container)) {
            if ($CreateParents) {
                if (-not $DryRun) {
                    New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
                }
            } else {
                Write-Output "[SKIP] $agentName (parent missing: $parentDir; pass -CreateParents to initialize)"
                continue
            }
        }
        if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) {
            if (-not $DryRun) {
                New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
            }
        }

        $manifestPath = Join-Path $targetDir ".skill-director-managed.json"
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
            try {
                $prevJson = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifestPath | ConvertFrom-Json
                $prevManagedProp = Get-OptProp $prevJson "managed"
                if ($prevManagedProp) { $prevManaged = @($prevManagedProp) }
            } catch {
                $manifestCorrupt = $true
                Write-Warning "[$agentName] Corrupt manifest at $manifestPath ($($_.Exception.Message)); skipping stale prune and manifest overwrite."
            }
        }

        # Prune previously managed skills that were deleted/renamed from repo
        if (-not $manifestCorrupt) {
            foreach ($oldName in $prevManaged) {
                if ("$oldName" -notmatch $skillNameRx) {
                    Write-Warning "[$agentName] Skipping invalid manifest entry '$oldName' during prune"
                    continue
                }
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
        if ($mode -notin @("junction", "copy")) {
            throw "Unsupported mode '$mode' for agent '$agentName' (expected 'junction' or 'copy')"
        }
        $updatedCount = 0
        $unchangedCount = 0
        $skippedCount = 0
        $syncLoopEntered = $true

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

        $syncCompleted = $true
        if (-not $DryRun -and -not $manifestCorrupt) {
            Write-ManagedManifest -Path $manifestPath -RepoRoot $repoRoot -Mode $mode -Managed @($effectiveManaged)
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
    } finally {
        # Persist partial manifest on mid-loop failure so newly copied skills are not orphaned on retry
        if (-not $DryRun -and -not $manifestCorrupt -and $syncLoopEntered -and -not $syncCompleted -and $manifestPath) {
            try {
                $partialSet = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::Ordinal)
                foreach ($n in $effectiveManaged) { [void]$partialSet.Add($n) }
                foreach ($old in $prevManaged) {
                    if (("$old" -match $skillNameRx) -and (Get-PathItemNoFollow -Path (Join-Path $targetDir $old))) {
                        [void]$partialSet.Add("$old")
                    }
                }
                Write-ManagedManifest -Path $manifestPath -RepoRoot $repoRoot -Mode $mode -Managed @($partialSet)
            } catch {
                Write-Warning "[$agentName] Failed to persist partial manifest: $($_.Exception.Message)"
            }
        }
    }
}

if ($failedAgents.Count -gt 0) {
    throw "Sync failed for agent(s): $($failedAgents -join ', ')"
}
