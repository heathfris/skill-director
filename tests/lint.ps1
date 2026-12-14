param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$AllowBloatedWrappers
)

$ErrorActionPreference = "Stop"
$skillsDir = Join-Path $RepoRoot "skills"
$sourcesPath = Join-Path $skillsDir "one_skill-director\sources.json"
$readmePath = Join-Path $RepoRoot "README.md"

$failures = [System.Collections.Generic.List[string]]::new()
function Fail([string]$msg) { $failures.Add($msg) }

# 1. PowerShell syntax check across all repo scripts
$psFiles = Get-ChildItem -Path $RepoRoot -Recurse -Filter "*.ps1" | Where-Object { $_.FullName -notmatch "\\upstream\\" }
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
if (-not (Test-Path $sourcesPath)) {
    Fail "Missing sources.json at $sourcesPath"
} else {
    try {
        $config = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
    } catch {
        Fail "Invalid JSON in sources.json: $($_.Exception.Message)"
        $config = $null
    }
}

if ($config) {
    $namingRegex = '^[a-z0-9]+_[a-z0-9]+(-[a-z0-9]+)*$'
    $seriesKeys = @($config.series.PSObject.Properties.Name)
    $localKeys = @($config.local_skills.PSObject.Properties.Name)
    $extKeys = @($config.external_skills.PSObject.Properties.Name)
    $allTracked = @($localKeys + $extKeys)

    # Duplicate check between local_skills and external_skills
    foreach ($k in $localKeys) {
        if ($k -in $extKeys) { Fail "Skill '$k' exists in both local_skills and external_skills" }
    }

    # Bidirectional parity with skills/ folders
    $diskDirs = @(Get-ChildItem -Path $skillsDir -Directory | Select-Object -ExpandProperty Name)
    foreach ($d in $diskDirs) {
        if ($d -notmatch $namingRegex) { Fail "Naming violation on folder 'skills/$d' (expected <series>_<kebab-case>)" }
        if ($d -notin $allTracked) { Fail "Untracked skill folder 'skills/$d' missing from sources.json" }
    }
    foreach ($t in $allTracked) {
        if ($t -notmatch $namingRegex) { Fail "Naming violation in sources.json key '$t'" }
        if ($t -notin $diskDirs) { Fail "Registered skill '$t' missing folder 'skills/$t'" }
    }

    # Validate each registered skill's metadata, SKILL.md, openai.yaml, and wrapper purity
    foreach ($group in @(
        @{ kind = "local";    map = $config.local_skills },
        @{ kind = "external"; map = $config.external_skills }
    )) {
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
            if (-not $entry.summary -or $entry.summary.Trim().Length -lt 4) {
                Fail "$name : missing or empty summary in sources.json"
            }

            $sDir = Join-Path $skillsDir $name
            $mdPath = Join-Path $sDir "SKILL.md"
            $yamlPath = Join-Path $sDir "agents\openai.yaml"

            if (-not (Test-Path $mdPath)) {
                Fail "$name : missing SKILL.md"
            } else {
                $rawMd = Get-Content -Raw -Encoding UTF8 $mdPath
                if ($rawMd -notmatch "(?m)^name:\s*$([regex]::Escape($name))\s*$") {
                    Fail "$name : SKILL.md frontmatter 'name:' does not match '$name'"
                }
                if ($rawMd -notmatch "(?m)^description:\s*.+") {
                    Fail "$name : SKILL.md missing frontmatter 'description:'"
                }

                if ($group.kind -eq "external") {
                    if ($rawMd -notmatch '<!-- UPSTREAM_ENTRY_START rel="([^"]+)" -->') {
                        Fail "$name : external wrapper SKILL.md missing UPSTREAM_ENTRY_START marker"
                    } else {
                        $relUp = $Matches[1]
                        $absUp = Join-Path $RepoRoot ($relUp -replace '/', '\')
                        if (-not (Test-Path $absUp)) {
                            Fail "$name : broken upstream target '$relUp'"
                        }
                    }
                    if (-not $AllowBloatedWrappers) {
                        # Pure pointer wrappers must not embed fenced CLI/shell blocks that could conflict with MCP defaults
                        $body = ($rawMd -replace '(?s)^---.*?---\s*', '')
                        if ($body -match '```(powershell|bash|sh|cmd)') {
                            Fail "$name : wrapper body embeds shell/CLI code fences (violates pure pointer rule; keep wrappers free of MCP-conflicting CLI blocks)"
                        }
                        if ($body.Length -gt 900) {
                            Fail "$name : wrapper body too bloated ($($body.Length) chars > 900; keep wrapper pure pointer)"
                        }
                    }
                }
            }

            if (-not (Test-Path $yamlPath)) {
                Fail "$name : missing agents/openai.yaml"
            } else {
                $rawYaml = Get-Content -Raw -Encoding UTF8 $yamlPath
                if ($rawYaml -notmatch "(?m)^\s*display_name:\s*`"$([regex]::Escape($name))`"\s*$") {
                    Fail "$name : agents/openai.yaml display_name must equal `"$name`" (Style A)"
                }
                if ($rawYaml -notmatch "(?m)^\s*short_description:\s*`".+`"\s*$") {
                    Fail "$name : agents/openai.yaml missing short_description"
                }
            }

            if ($group.kind -eq "external") {
                if (-not $entry.repo -or -not $entry.upstream_dir) {
                    Fail "$name : external_skills entry missing repo or upstream_dir"
                } else {
                    $upDirAbs = Join-Path $RepoRoot ($entry.upstream_dir -replace '/', '\')
                    if (-not (Test-Path $upDirAbs)) {
                        Fail "$name : upstream_dir missing on disk ($($entry.upstream_dir))"
                    }
                }
            }
        }
    }

    # 3. README.md sync check (every tracked skill must appear in README.md)
    if (-not (Test-Path $readmePath)) {
        Fail "Missing README.md"
    } else {
        $readmeText = Get-Content -Raw -Encoding UTF8 $readmePath
        foreach ($t in $allTracked) {
            if ($readmeText -notmatch [regex]::Escape("[``$t``](skills/$t/SKILL.md)")) {
                Fail "README.md out of sync: missing link for '$t' (run director.ps1 -GenReadme)"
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
