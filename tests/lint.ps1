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

# 2. sources.json schema & JSON validity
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
    $namingRegex = '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$'
    $repoRegex   = '^[^/\s]+/[^/\s]+$'
    $markerRx    = '(?s)<!-- UPSTREAM_ENTRY_START rel="([^"]+)" -->.*?<!-- UPSTREAM_ENTRY_END -->'
    $yamlDqValRx = '^(?:[^"\\\r\n]|\\(?:["\\/0abtnvfre _NLP]|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|U[0-9a-fA-F]{8}))+$'

    if ($null -eq $config.series)          { Fail "sources.json missing 'series'" }
    if ($null -eq $config.local_skills)    { Fail "sources.json missing 'local_skills'" }
    if ($null -eq $config.external_skills) { Fail "sources.json missing 'external_skills'" }

    # agent_targets schema
    if ($null -eq $config.agent_targets) {
        Fail "sources.json missing 'agent_targets'"
    } else {
        foreach ($ap in $config.agent_targets.PSObject.Properties) {
            $aName = $ap.Name; $aVal = $ap.Value
            if (-not $aVal.path -or "$($aVal.path)".Trim().Length -eq 0) {
                Fail "agent_targets.$aName : missing path"
            }
            if ($aVal.mode -notin @("copy", "junction")) {
                Fail "agent_targets.$aName : invalid mode '$($aVal.mode)' (expected copy or junction)"
            }
        }
    }

    $seriesKeys = Get-PropNames $config.series
    $localKeys  = Get-PropNames $config.local_skills
    $extKeys    = Get-PropNames $config.external_skills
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
        @{ kind = "local";    map = $config.local_skills },
        @{ kind = "external"; map = $config.external_skills }
    )) {
        if ($null -eq $group.map) { continue }
        foreach ($p in $group.map.PSObject.Properties) {
            $name = $p.Name
            $entry = $p.Value
            $prefix = ($name -split '_', 2)[0]

            if ($entry.series -ne $prefix) {
                Fail "$name : sources.json series '$($entry.series)' does not match prefix '$prefix'"
            }
            if ($entry.series -notin $seriesKeys) {
                Fail "$name : series '$($entry.series)' is not registered in sources.json.series"
            }
            if (-not $entry.summary -or "$($entry.summary)".Trim().Length -lt 4) {
                Fail "$name : missing or empty summary in sources.json"
            }

            if ($entry.runtime) {
                [void]$runtimeSkills.Add($name)
                if (-not $entry.runtime.dir -or "$($entry.runtime.dir)".Trim().Length -eq 0) {
                    Fail "$name : runtime missing 'dir'"
                }
                if ($entry.runtime.release_repo -and ($entry.runtime.release_repo -notmatch $repoRegex)) {
                    Fail "$name : runtime.release_repo '$($entry.runtime.release_repo)' must be 'owner/repo'"
                }
            }

            if ($group.kind -eq "external") {
                if (-not $entry.repo -or ($entry.repo -notmatch $repoRegex)) {
                    Fail "$name : external_skills entry missing or invalid repo ('$($entry.repo)', expected owner/repo)"
                }
                if (-not $entry.upstream_dir -or "$($entry.upstream_dir)".Trim().Length -eq 0) {
                    Fail "$name : external_skills entry missing upstream_dir"
                } else {
                    $normUpDir = ($entry.upstream_dir -replace '\\', '/').TrimEnd('/')
                    [void]$trackedUpstreamDirs.Add($normUpDir)
                    $upDirAbs = Join-RelPath $RepoRoot $normUpDir
                    if (-not (Test-Path -LiteralPath $upDirAbs -PathType Container)) {
                        Fail "$name : upstream_dir missing on disk ($($entry.upstream_dir))"
                    }
                }
            }

            $sDir = Join-Path $skillsDir $name
            $mdPath = Join-Path $sDir "SKILL.md"
            $yamlPath = Join-RelPath $sDir "agents/openai.yaml"

            # SKILL.md frontmatter + wrapper marker/purity checks
            if (-not (Test-Path -LiteralPath $mdPath -PathType Leaf)) {
                Fail "$name : missing SKILL.md"
            } else {
                $rawMd = Get-Content -Raw -Encoding UTF8 $mdPath
                if ($rawMd -notmatch '(?s)\A---[ \t]*\r?\n(.*?)\r?\n---[ \t]*(?:\r?\n|\z)') {
                    Fail "$name : SKILL.md missing valid YAML frontmatter delimited by ---"
                } else {
                    $fm = $Matches[1]
                    if ($fm -notmatch "(?m)^name:[ \t]*$([regex]::Escape($name))[ \t]*$") {
                        Fail "$name : SKILL.md frontmatter 'name:' does not match '$name'"
                    }
                    $hasInlineDesc = $fm -match '(?m)^description:[ \t]*(?![>|][+-]?[ \t]*$)\S'
                    $hasBlockDesc  = $fm -match '(?m)^description:[ \t]*[>|][+-]?[ \t]*\r?\n(?:[ \t]*\r?\n)*[ \t]+\S'
                    if (-not ($hasInlineDesc -or $hasBlockDesc)) {
                        Fail "$name : SKILL.md missing or blank frontmatter 'description:'"
                    }
                }

                if ($group.kind -eq "external") {
                    if ($rawMd -notmatch $markerRx) {
                        Fail "$name : external wrapper SKILL.md missing paired UPSTREAM_ENTRY_START/END markers"
                    } else {
                        $relUp = ($Matches[1] -replace '\\', '/')
                        if ($entry.upstream_dir) {
                            $expectedRel = (($entry.upstream_dir -replace '\\', '/').TrimEnd('/')) + "/SKILL.md"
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
                        $body = ($rawMd -replace '(?s)\A---[ \t]*\r?\n.*?\r?\n---[ \t]*(?:\r?\n|\z)', '')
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

            # agents/openai.yaml structure & sources.json parity
            if (-not (Test-Path -LiteralPath $yamlPath -PathType Leaf)) {
                Fail "$name : missing agents/openai.yaml"
            } else {
                $rawYaml = Get-Content -Raw -Encoding UTF8 $yamlPath
                $yamlLines = @($rawYaml -split '\r?\n')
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
                    } elseif ($entry.summary) {
                        $expectedSd = (("$($entry.summary)" -replace '[\r\n\t]+', ' ').Trim() -replace '\\', '\\' -replace '"', '\"')
                        if ($sdVal -ne $expectedSd) {
                            Fail "$name : agents/openai.yaml short_description out of sync with sources.json summary"
                        }
                    }
                }
            }
        }
    }

    # 3. Orphan upstream/<repoSlug>/<skillDir> (and empty top-level upstream/<repoSlug>) detection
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

    # 4. Bidirectional README.md sync check
    if (-not (Test-Path -LiteralPath $readmePath -PathType Leaf)) {
        Fail "Missing README.md"
    } else {
        $readmeText = Get-Content -Raw -Encoding UTF8 $readmePath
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
        # Reverse: runtime dependency table must not reference deleted/unknown skills
        if ($readmeText -match '(?s)## 本地引擎依赖.*?(?=\r?\n## |\z)') {
            $rtSection = $Matches[0]
            foreach ($rm in [regex]::Matches($rtSection, '(?m)^\|\s*`([a-z0-9]+_[a-z0-9-]+)`\s*\|')) {
                $rtName = $rm.Groups[1].Value
                if (-not $runtimeSkills.Contains($rtName)) {
                    Fail "README.md runtime table contains stale/unknown skill '$rtName' (run director.ps1 -GenReadme)"
                }
            }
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
