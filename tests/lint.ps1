#Requires -Version 7.0
param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$AllowBloatedWrappers
)

$ErrorActionPreference = "Stop"

function Join-RelPath([string]$Base, [string]$Rel) {
    $parts = @($Base) + @($Rel -split '[/\\]' | Where-Object { $_ -ne '' })
    return [System.IO.Path]::Combine([string[]]$parts)
}

function Get-PropNames($Obj) {
    if ($null -eq $Obj) { return @() }
    return @($Obj.PSObject.Properties | ForEach-Object { $_.Name })
}

function Get-OptProp($Obj, [string]$Name) {
    if ($null -eq $Obj) { return $null }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Test-HasProp($Obj, [string]$Name) {
    return ($null -ne $Obj) -and ($null -ne $Obj.PSObject.Properties[$Name])
}

$skillsDir = Join-Path $RepoRoot "skills"
$sourcesPath = Join-RelPath $skillsDir "one_skill-director/sources.json"
$readmePath = Join-Path $RepoRoot "README.md"

$failures = [System.Collections.Generic.List[string]]::new()
function Fail([string]$Msg) { $failures.Add($Msg) }

# 1. PowerShell syntax check across all repo scripts (excluding upstream/)
$psFiles = @(Get-ChildItem -Path $RepoRoot -Recurse -Filter "*.ps1" | Where-Object { $_.FullName -notmatch '[\\/]upstream[\\/]' })
foreach ($f in $psFiles) {
    $tokens = $null; $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        foreach ($e in $parseErrors) {
            Fail "PS syntax error in $($f.Name):$($e.Extent.StartLineNumber): $($e.Message)"
        }
    }
}

# 2. UTF-8 no-BOM & LF-only gate across all non-upstream text files (root, skills/, tests/, .github/)
$textExts = @(".ps1", ".json", ".md", ".yml", ".yaml")
$textFiles = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
foreach ($f in (Get-ChildItem -LiteralPath $RepoRoot -File -ErrorAction SilentlyContinue)) {
    if ($f.Extension.ToLowerInvariant() -in $textExts) { [void]$textFiles.Add($f) }
}
foreach ($sub in @("skills", "tests", ".github")) {
    $subDir = Join-Path $RepoRoot $sub
    if (Test-Path -LiteralPath $subDir -PathType Container) {
        foreach ($f in (Get-ChildItem -LiteralPath $subDir -Recurse -File -ErrorAction SilentlyContinue)) {
            if ($f.Extension.ToLowerInvariant() -in $textExts) { [void]$textFiles.Add($f) }
        }
    }
}
$rootPrefixLen = $RepoRoot.TrimEnd('\', '/').Length + 1
foreach ($tf in $textFiles) {
    $relPath = $tf.FullName.Substring($rootPrefixLen).Replace('\', '/')
    $bytes = [System.IO.File]::ReadAllBytes($tf.FullName)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        Fail "UTF-8 BOM not allowed in '$relPath' (save as UTF-8 without BOM)"
    }
    $rawText = [System.Text.Encoding]::UTF8.GetString($bytes)
    if ($rawText.Contains("`r")) {
        Fail "CR/CRLF line endings not allowed in '$relPath' (normalize to LF)"
    }
}

# 3. sources.json schema & JSON validity
$config = $null
if (-not (Test-Path -LiteralPath $sourcesPath -PathType Leaf)) {
    Fail "Missing sources.json at $sourcesPath"
} else {
    try {
        $config = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
    } catch {
        Fail "Invalid JSON in sources.json: $($_.Exception.Message)"
    }
}

$allTracked = @()
if ($config) {
    $namingRegex   = '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$'
    $repoRegex     = '^[^/\s]+/[^/\s]+$'
    $markerRx      = '(?s)<!-- UPSTREAM_ENTRY_START rel="([^"]+)" -->.*?<!-- UPSTREAM_ENTRY_END -->'
    $yamlDqValRx   = '^(?:[^"\\\r\n]|\\(?:["\\/0abtnvfre _NLP]|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|U[0-9a-fA-F]{8}))+$'
    $shellMetaRx   = '[&|><;`$\r\n]'

    $seriesObj  = Get-OptProp $config "series"
    $localObj   = Get-OptProp $config "local_skills"
    $extObj     = Get-OptProp $config "external_skills"
    $targetsObj = Get-OptProp $config "agent_targets"

    if ($null -eq $seriesObj)  { Fail "sources.json missing 'series'" }
    if ($null -eq $localObj)   { Fail "sources.json missing 'local_skills'" }
    if ($null -eq $extObj)     { Fail "sources.json missing 'external_skills'" }

    # agent_targets schema
    if ($null -eq $targetsObj) {
        Fail "sources.json missing 'agent_targets'"
    } else {
        foreach ($ap in $targetsObj.PSObject.Properties) {
            $aName = $ap.Name; $aVal = $ap.Value
            $aPath = Get-OptProp $aVal "path"
            $aMode = Get-OptProp $aVal "mode"
            if (-not $aPath -or "$aPath".Trim().Length -eq 0) {
                Fail "agent_targets.$aName : missing path"
            }
            if ($aMode -notin @("copy", "junction")) {
                Fail "agent_targets.$aName : invalid mode '$aMode' (expected copy or junction)"
            }
        }
    }

    $seriesKeys = Get-PropNames $seriesObj
    $localKeys  = Get-PropNames $localObj
    $extKeys    = Get-PropNames $extObj
    $allTracked = @($localKeys + $extKeys)

    # Duplicate check between local_skills and external_skills
    foreach ($k in $localKeys) {
        if ($k -in $extKeys) { Fail "Skill '$k' exists in both local_skills and external_skills" }
    }

    # Bidirectional parity with skills/ folders
    $diskDirs = if (Test-Path -LiteralPath $skillsDir -PathType Container) {
        @(Get-ChildItem -Path $skillsDir -Directory | Select-Object -ExpandProperty Name)
    } else {
        Fail "Missing skills/ directory at $skillsDir"
        @()
    }
    foreach ($d in $diskDirs) {
        if ($d -notmatch $namingRegex) { Fail "Naming violation on folder 'skills/$d' (expected <series>_<kebab-case>)" }
        if ($d -notin $allTracked) { Fail "Untracked skill folder 'skills/$d' missing from sources.json" }
    }
    foreach ($t in $allTracked) {
        if ($t -notmatch $namingRegex) { Fail "Naming violation in sources.json key '$t'" }
        if ($t -notin $diskDirs) { Fail "Registered skill '$t' missing folder 'skills/$t'" }
    }

    $trackedUpstreamDirs = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $runtimeSkills = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

    # Validate each registered skill's metadata, SKILL.md, openai.yaml, and wrapper purity
    foreach ($group in @(
        @{ kind = "local";    map = $localObj },
        @{ kind = "external"; map = $extObj }
    )) {
        if ($null -eq $group.map) { continue }
        foreach ($p in $group.map.PSObject.Properties) {
            $name = $p.Name
            $entry = $p.Value
            $prefix = ($name -split '_', 2)[0]

            $entrySeries  = Get-OptProp $entry "series"
            $entrySummary = Get-OptProp $entry "summary"
            $entryRuntime = Get-OptProp $entry "runtime"

            if ($entrySeries -ne $prefix) {
                Fail "$name : sources.json series '$entrySeries' does not match prefix '$prefix'"
            }
            if ($entrySeries -notin $seriesKeys) {
                Fail "$name : series '$entrySeries' is not registered in sources.json.series"
            }
            if (-not $entrySummary -or "$entrySummary".Trim().Length -lt 4) {
                Fail "$name : missing or empty summary in sources.json"
            }

            if ($entryRuntime) {
                [void]$runtimeSkills.Add($name)
                $rtDir     = Get-OptProp $entryRuntime "dir"
                $rtRelRepo = Get-OptProp $entryRuntime "release_repo"
                $rtVerify  = Get-OptProp $entryRuntime "verify"
                if (-not $rtDir -or "$rtDir".Trim().Length -eq 0) {
                    Fail "$name : runtime missing 'dir'"
                }
                if ($rtRelRepo -and ("$rtRelRepo" -notmatch $repoRegex)) {
                    Fail "$name : runtime.release_repo '$rtRelRepo' must be 'owner/repo'"
                }
                if ($rtVerify -and ("$rtVerify" -match $shellMetaRx)) {
                    Fail "$name : runtime.verify contains disallowed shell metacharacter(s): '$rtVerify'"
                }
            }

            $entryUpDir = Get-OptProp $entry "upstream_dir"
            if ($group.kind -eq "external") {
                $entryRepo   = Get-OptProp $entry "repo"
                $entryBranch = Get-OptProp $entry "branch"
                $entryUpName = Get-OptProp $entry "upstream_name"
                if (-not $entryRepo -or ("$entryRepo" -notmatch $repoRegex)) {
                    Fail "$name : external_skills entry missing or invalid repo ('$entryRepo', expected owner/repo)"
                }
                if (-not $entryBranch -or "$entryBranch".Trim().Length -eq 0) {
                    Fail "$name : external_skills entry missing 'branch'"
                }
                if (-not $entryUpName -or "$entryUpName".Trim().Length -eq 0) {
                    Fail "$name : external_skills entry missing 'upstream_name'"
                }
                if (-not (Test-HasProp $entry "subpath") -or $null -eq (Get-OptProp $entry "subpath")) {
                    Fail "$name : external_skills entry missing 'subpath' property"
                }
                if (-not $entryUpDir -or "$entryUpDir".Trim().Length -eq 0) {
                    Fail "$name : external_skills entry missing upstream_dir"
                } else {
                    $normUpDir = ("$entryUpDir" -replace '\\', '/').TrimEnd('/')
                    [void]$trackedUpstreamDirs.Add($normUpDir)
                    $upDirAbs = Join-RelPath $RepoRoot $normUpDir
                    if (-not (Test-Path -LiteralPath $upDirAbs -PathType Container)) {
                        Fail "$name : upstream_dir missing on disk ($entryUpDir)"
                    }
                }
            }

            $sDir = Join-Path $skillsDir $name
            $mdPath = Join-Path $sDir "SKILL.md"
            $yamlPath = Join-RelPath $sDir "agents/openai.yaml"

            # SKILL.md frontmatter + wrapper marker/purity checks (CRLF-normalized before regex)
            if (-not (Test-Path -LiteralPath $mdPath -PathType Leaf)) {
                Fail "$name : missing SKILL.md"
            } else {
                $rawMd = ((Get-Content -Raw -Encoding UTF8 $mdPath) -replace "`r`n", "`n" -replace "`r", "`n")
                if ($rawMd -notmatch '(?s)\A---[ \t]*\n(.*?)\n---[ \t]*(?:\n|\z)') {
                    Fail "$name : SKILL.md missing valid YAML frontmatter delimited by ---"
                } else {
                    $fm = $Matches[1]
                    if ($fm -notmatch "(?m)^name:[ \t]*$([regex]::Escape($name))[ \t]*$") {
                        Fail "$name : SKILL.md frontmatter 'name:' does not match '$name'"
                    }
                    $hasInlineDesc = $fm -match '(?m)^description:[ \t]*(?![>|][+-]?[ \t]*$)\S'
                    $hasBlockDesc  = $fm -match '(?m)^description:[ \t]*[>|][+-]?[ \t]*\n(?:[ \t]*\n)*[ \t]+\S'
                    if (-not ($hasInlineDesc -or $hasBlockDesc)) {
                        Fail "$name : SKILL.md missing or blank frontmatter 'description:'"
                    }
                }

                if ($group.kind -eq "external") {
                    if ($rawMd -notmatch $markerRx) {
                        Fail "$name : external wrapper SKILL.md missing paired UPSTREAM_ENTRY_START/END markers"
                    } else {
                        $relUp = ($Matches[1] -replace '\\', '/')
                        if ($entryUpDir) {
                            $expectedRel = (("$entryUpDir" -replace '\\', '/').TrimEnd('/')) + "/SKILL.md"
                            if ($relUp -ne $expectedRel) {
                                Fail "$name : UPSTREAM_ENTRY_START rel '$relUp' does not match expected '$expectedRel'"
                            }
                        }
                        $absUp = Join-RelPath $RepoRoot $relUp
                        if (-not (Test-Path -LiteralPath $absUp -PathType Leaf)) {
                            Fail "$name : broken upstream target file '$relUp'"
                        }
                    }

                    if (-not $AllowBloatedWrappers) {
                        $body = ($rawMd -replace '(?s)\A---[ \t]*\n.*?\n---[ \t]*(?:\n|\z)', '')
                        if ($body -match '(?m)^\s*(```|~~~)') {
                            Fail "$name : wrapper body embeds fenced code block (violates pure pointer rule; keep wrappers free of MCP-conflicting CLI blocks)"
                        }
                        $prose = ([regex]::Replace($body, $markerRx, '')).Trim()
                        if ($prose.Length -gt 900) {
                            Fail "$name : wrapper prose too bloated ($($prose.Length) chars > 900; keep wrapper pure pointer)"
                        }
                    }
                }
            }

            # agents/openai.yaml structure & sources.json parity (CRLF-normalized before regex)
            if (-not (Test-Path -LiteralPath $yamlPath -PathType Leaf)) {
                Fail "$name : missing agents/openai.yaml"
            } else {
                $rawYaml = ((Get-Content -Raw -Encoding UTF8 $yamlPath) -replace "`r`n", "`n" -replace "`r", "`n")
                $yamlLines = @($rawYaml -split "`n")
                if ($rawYaml -match "`t") {
                    Fail "$name : agents/openai.yaml contains raw tab character (invalid YAML indentation)"
                }
                if ($yamlLines.Count -lt 3 -or $yamlLines[0] -notmatch '^interface:[ \t]*$') {
                    Fail "$name : agents/openai.yaml must start with top-level 'interface:'"
                } else {
                    for ($i = 1; $i -lt $yamlLines.Count; $i++) {
                        $ln = $yamlLines[$i]
                        if ($ln -match '^[ \t]*$' -or $ln -match '^[ \t]*#') { continue }
                        if ($ln -notmatch '^  +[a-z_]+:[ \t]*.+$') {
                            Fail "$name : agents/openai.yaml invalid YAML line $($i + 1): $ln"
                        }
                    }
                }
                if ($rawYaml -notmatch "(?m)^  +display_name:[ \t]*`"$([regex]::Escape($name))`"[ \t]*$") {
                    Fail "$name : agents/openai.yaml display_name must be indented under interface: and equal `"$name`" (Style A)"
                }
                if ($rawYaml -notmatch '(?m)^  +short_description:[ \t]*"(.*)"[ \t]*$') {
                    Fail "$name : agents/openai.yaml missing indented quoted short_description"
                } else {
                    $sdVal = $Matches[1]
                    if ($sdVal -cnotmatch $yamlDqValRx) {
                        Fail "$name : agents/openai.yaml short_description has invalid YAML double-quoted escaping or unescaped quotes"
                    } elseif ($entrySummary) {
                        $expectedSd = (("$entrySummary" -replace '[\r\n\t]+', ' ').Trim() -replace '\\', '\\' -replace '"', '\"')
                        if ($sdVal -ne $expectedSd) {
                            Fail "$name : agents/openai.yaml short_description out of sync with sources.json summary"
                        }
                    }
                }
            }
        }
    }

    # 4. Orphan upstream/<repoSlug>/<skillDir> (and empty top-level upstream/<repoSlug>) detection
    $upstreamRoot = Join-Path $RepoRoot "upstream"
    if (Test-Path -LiteralPath $upstreamRoot -PathType Container) {
        foreach ($repoDir in (Get-ChildItem -Path $upstreamRoot -Directory)) {
            $childDirs = @(Get-ChildItem -Path $repoDir.FullName -Directory)
            if ($childDirs.Count -eq 0) {
                Fail "Empty/orphan upstream repo directory 'upstream/$($repoDir.Name)' has no tracked skill subdirectories"
                continue
            }
            foreach ($skillDir in $childDirs) {
                $relDir = "upstream/$($repoDir.Name)/$($skillDir.Name)"
                if (-not $trackedUpstreamDirs.Contains($relDir)) {
                    Fail "Orphan upstream directory '$relDir' is not referenced by any external_skills entry"
                }
            }
        }
    }

    # 5. Bidirectional README.md sync check (skill links + runtime dependency table)
    if (-not (Test-Path -LiteralPath $readmePath -PathType Leaf)) {
        Fail "Missing README.md"
    } else {
        $readmeText = ((Get-Content -Raw -Encoding UTF8 $readmePath) -replace "`r`n", "`n" -replace "`r", "`n")
        # Forward: every tracked skill must appear
        foreach ($t in $allTracked) {
            if ($readmeText -notmatch [regex]::Escape("[``$t``](skills/$t/SKILL.md)")) {
                Fail "README.md out of sync: missing link for '$t' (run director.ps1 -GenReadme)"
            }
        }
        # Reverse: skill table links must not reference deleted/unknown skills
        $linkMatches = [regex]::Matches($readmeText, '\[`([^`]+)`\]\(skills/([^/]+)/SKILL\.md\)')
        foreach ($m in $linkMatches) {
            $label = $m.Groups[1].Value
            $folder = $m.Groups[2].Value
            if ($label -ne $folder) {
                Fail "README.md skill link mismatch: label '$label' != path 'skills/$folder/SKILL.md'"
            }
            if ($label -notin $allTracked) {
                Fail "README.md contains stale/unknown skill entry '$label' (run director.ps1 -GenReadme)"
            }
        }
        # Bidirectional: runtime dependency table parity
        $hasRtSection = $readmeText -match '(?s)## 本地引擎依赖.*?(?=\n## |\z)'
        if ($hasRtSection) {
            $rtSection = $Matches[0]
            $readmeRtSkills = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
            foreach ($rm in [regex]::Matches($rtSection, '(?m)^\|\s*`([a-z0-9]+_[a-z0-9-]+)`\s*\|')) {
                $rtName = $rm.Groups[1].Value
                [void]$readmeRtSkills.Add($rtName)
                if (-not $runtimeSkills.Contains($rtName)) {
                    Fail "README.md runtime table contains stale/unknown skill '$rtName' (run director.ps1 -GenReadme)"
                }
            }
            foreach ($rs in $runtimeSkills) {
                if (-not $readmeRtSkills.Contains($rs)) {
                    Fail "README.md runtime table missing skill '$rs' (run director.ps1 -GenReadme)"
                }
            }
        } elseif ($runtimeSkills.Count -gt 0) {
            Fail "README.md missing '## 本地引擎依赖' section for $($runtimeSkills.Count) runtime skill(s) (run director.ps1 -GenReadme)"
        }
    }
}

if ($failures.Count -gt 0) {
    Write-Output "LINT FAILED ($($failures.Count) issue(s)):"
    foreach ($f in $failures) { Write-Output "  [FAIL] $f" }
    exit 1
}

Write-Output "LINT PASSED: $($allTracked.Count) skills, $($psFiles.Count) scripts verified clean."
exit 0
