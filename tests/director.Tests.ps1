#Requires -Version 7.0
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$gitCmd = Get-Command git -ErrorAction SilentlyContinue
$gitExe = if ($gitCmd) {
    $gitCmd.Source
} elseif (Test-Path "F:\Backend\Git\Git\cmd\git.exe") {
    "F:\Backend\Git\Git\cmd\git.exe"
} else {
    throw "git not found"
}

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("sd_test_" + [guid]::NewGuid().ToString("N"))
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Assert-True([bool]$Cond, [string]$Msg) {
    if (-not $Cond) { throw "ASSERTION FAILED: $Msg" }
}

function Invoke-Script {
    param(
        [string]$File,
        [string[]]$ArgList = @(),
        [switch]$ExpectFail,
        [string]$Label = $File
    )
    $out = & pwsh -NoProfile -File $File @ArgList 2>&1
    $code = $LASTEXITCODE
    $text = ($out | ForEach-Object { "$_" }) -join "`n"
    if ($ExpectFail) {
        Assert-True ($code -ne 0) "$Label expected non-zero exit, got 0.`nOutput:`n$text"
    } else {
        Assert-True ($code -eq 0) "$Label failed (exit $code).`nOutput:`n$text"
    }
    return $text
}

try {
    Write-Output "=== Setting up isolated test repo at $tempDir ==="
    & $gitExe clone --quiet $repoRoot $tempDir
    if ($LASTEXITCODE -ne 0) { throw "git clone failed" }

    # Ensure sandbox is on a real branch (CI actions/checkout leaves HEAD detached)
    & $gitExe -C $tempDir checkout --quiet -B main
    if ($LASTEXITCODE -ne 0) { throw "git checkout -B main failed" }

    # Overlay live working tree cleanly (including README.md, upstream, and repo config)
    foreach ($sub in @("tests", "skills", "upstream", "sync-agents.ps1", "README.md", ".gitattributes", ".gitignore")) {
        $src = Join-Path $repoRoot $sub
        $dst = Join-Path $tempDir $sub
        if (Test-Path -LiteralPath $src) {
            if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
            Copy-Item -Recurse -Force $src $dst
        }
    }

    & $gitExe -C $tempDir config user.name "test-runner"
    & $gitExe -C $tempDir config user.email "test@local"

    # Commit overlaid working-tree edits once as a clean baseline so action commits only contain their own changes
    $dirty = (& $gitExe -C $tempDir status --porcelain)
    if ($dirty) {
        & $gitExe -C $tempDir add -A
        if ($LASTEXITCODE -ne 0) { throw "git add baseline failed" }
        & $gitExe -C $tempDir commit --quiet -m "test: baseline"
        if ($LASTEXITCODE -ne 0) { throw "git commit baseline failed" }
    }

    $dirScript  = [System.IO.Path]::Combine($tempDir, "skills", "one_skill-director", "scripts", "director.ps1")
    $lintScript = [System.IO.Path]::Combine($tempDir, "tests", "lint.ps1")
    $syncScript = Join-Path $tempDir "sync-agents.ps1"
    $sourcesPath = [System.IO.Path]::Combine($tempDir, "skills", "one_skill-director", "sources.json")
    $readmePath  = Join-Path $tempDir "README.md"

    # Test 1: Baseline lint (includes strict wrapper purity by default)
    Write-Output "[TEST 1] Baseline lint.ps1 ..."
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Baseline lint")

    # Test 2: -Add local skill in synthetic collision-free series
    Write-Output "[TEST 2] director -Add local skill in synthetic series ..."
    [void](Invoke-Script -File $dirScript -ArgList @("-Add", "-Skill", "zzztest_json-check", "-Summary", "校验 JSON 文件语法", "-NoSync", "-LocalOnly") -Label "-Add")
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-check", "SKILL.md"))) "Added SKILL.md missing"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-check", "agents", "openai.yaml"))) "Added openai.yaml missing"
    Assert-True ((Get-Content -Raw -Encoding UTF8 $readmePath) -match [regex]::Escape('[`zzztest_json-check`](skills/zzztest_json-check/SKILL.md)')) "README.md missing added skill"
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Lint after -Add")

    # Test 3: Same-series -Rename & README cleanup
    Write-Output "[TEST 3] director -Rename zzztest_json-check -> zzztest_json-lint ..."
    [void](Invoke-Script -File $dirScript -ArgList @("-Rename", "-Skill", "zzztest_json-check", "-To", "zzztest_json-lint", "-NoSync", "-LocalOnly") -Label "Same-series -Rename")
    Assert-True (-not (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-check")))) "Old folder still exists"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-lint", "SKILL.md"))) "Renamed SKILL.md missing"
    $readmeAfterRename = Get-Content -Raw -Encoding UTF8 $readmePath
    Assert-True ($readmeAfterRename -notmatch [regex]::Escape('zzztest_json-check')) "README.md still references old name after -Rename"
    Assert-True ($readmeAfterRename -match [regex]::Escape('[`zzztest_json-lint`](skills/zzztest_json-lint/SKILL.md)')) "README.md missing new name after -Rename"
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Lint after same-series -Rename")

    # Test 4: Cross-series -Rename auto-registers new series in sources.json
    Write-Output "[TEST 4] director cross-series -Rename zzztest_json-lint -> zzzother_json-lint ..."
    [void](Invoke-Script -File $dirScript -ArgList @("-Rename", "-Skill", "zzztest_json-lint", "-To", "zzzother_json-lint", "-NoSync", "-LocalOnly") -Label "Cross-series -Rename")
    Assert-True (-not (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-lint")))) "Old cross-series folder still exists"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "SKILL.md"))) "Cross-series renamed SKILL.md missing"
    $cfgAfterCross = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
    Assert-True (@($cfgAfterCross.series.PSObject.Properties | ForEach-Object Name) -contains "zzzother") "Cross-series -Rename did not auto-register 'zzzother' in sources.json.series"
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Lint after cross-series -Rename")

    # Test 5: -Rollback removes extra files added after target commit
    Write-Output "[TEST 5] director -Rollback removes files added after target commit ..."
    $shaBeforeExtra = (& $gitExe -C $tempDir rev-parse HEAD).Trim()
    $extraFile = [System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "extra.md")
    [System.IO.File]::WriteAllText($extraFile, "temporary file`n", $utf8NoBom)
    & $gitExe -C $tempDir add -A
    & $gitExe -C $tempDir commit --quiet -m "test: add extra.md"
    if ($LASTEXITCODE -ne 0) { throw "git commit extra.md failed" }

    [void](Invoke-Script -File $dirScript -ArgList @("-Rollback", "-Skill", "zzzother_json-lint", "-To", $shaBeforeExtra, "-NoSync", "-LocalOnly") -Label "-Rollback extra.md")
    Assert-True (-not (Test-Path -LiteralPath $extraFile)) "Rollback left behind extra.md added after target commit"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "SKILL.md"))) "Rollback removed original SKILL.md"
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Lint after extra.md -Rollback")

    # Test 6: -Remove external skill & -Rollback resurrection (dynamically resolved from sources.json)
    $cfgNow = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
    $extProp = $cfgNow.external_skills.PSObject.Properties | Select-Object -First 1
    Assert-True ($null -ne $extProp) "Expected at least one external skill in sources.json"
    $extName = $extProp.Name
    $extUpParts = @($tempDir) + @($extProp.Value.upstream_dir -split '[/\\]' | Where-Object { $_ -ne '' })
    $extUpAbs = [System.IO.Path]::Combine([string[]]$extUpParts)

    Write-Output "[TEST 6] director -Remove $extName & -Rollback resurrection ..."
    $beforeDelSha = (& $gitExe -C $tempDir rev-parse HEAD).Trim()
    [void](Invoke-Script -File $dirScript -ArgList @("-Remove", "-Skill", $extName, "-NoSync", "-LocalOnly") -Label "-Remove $extName")
    Assert-True (-not (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", $extName)))) "Removed wrapper still exists"
    Assert-True (-not (Test-Path -LiteralPath $extUpAbs)) "Removed upstream still exists"
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Lint after -Remove $extName")

    [void](Invoke-Script -File $dirScript -ArgList @("-Rollback", "-Skill", $extName, "-To", $beforeDelSha, "-NoSync", "-LocalOnly") -Label "-Rollback resurrection $extName")
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", $extName, "SKILL.md"))) "Resurrected wrapper missing"
    Assert-True (Test-Path (Join-Path $extUpAbs "SKILL.md")) "Resurrected upstream missing"
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Lint after resurrection")

    # Test 7: Conflicting action flags (-CheckOnly -Update) fail fast without mutating repo
    Write-Output "[TEST 7] Conflicting flags (-CheckOnly -Update) fail fast ..."
    $headBeforeConflict = (& $gitExe -C $tempDir rev-parse HEAD).Trim()
    [void](Invoke-Script -File $dirScript -ArgList @("-CheckOnly", "-Update", "-NoSync", "-LocalOnly") -ExpectFail -Label "Conflicting flags")
    Assert-True (((& $gitExe -C $tempDir rev-parse HEAD).Trim()) -eq $headBeforeConflict) "Conflicting flags mutated HEAD"
    Assert-True (-not (& $gitExe -C $tempDir status --porcelain)) "Conflicting flags left dirty working tree"

    # Test 8: sync-agents.ps1 -DryRun exits 0 cleanly
    Write-Output "[TEST 8] sync-agents.ps1 -DryRun ..."
    [void](Invoke-Script -File $syncScript -ArgList @("-DryRun") -Label "sync-agents.ps1 -DryRun")

    # Test 9: Negative lint tests (invalid name, wrapper fenced code block, stale README entry)
    Write-Output "[TEST 9] Negative lint checks ..."
    $badDir = [System.IO.Path]::Combine($tempDir, "skills", "BadName")
    New-Item -ItemType Directory -Path $badDir -Force | Out-Null
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Invalid skill name")
    Remove-Item -LiteralPath $badDir -Recurse -Force

    $extMd = [System.IO.Path]::Combine($tempDir, "skills", $extName, "SKILL.md")
    $origExtMd = Get-Content -Raw -Encoding UTF8 $extMd
    [System.IO.File]::WriteAllText($extMd, ($origExtMd + "`n~~~pwsh`necho leak`n~~~`n"), $utf8NoBom)
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Wrapper fenced code block")
    [System.IO.File]::WriteAllText($extMd, $origExtMd, $utf8NoBom)

    $origReadme = Get-Content -Raw -Encoding UTF8 $readmePath
    [System.IO.File]::WriteAllText($readmePath, ($origReadme + "`n| [``zzzghost_stale``](skills/zzzghost_stale/SKILL.md) | ``zzzghost_stale`` | 本地自建 | stale | Local | — |`n"), $utf8NoBom)
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Stale README skill entry")
    [System.IO.File]::WriteAllText($readmePath, $origReadme, $utf8NoBom)

    Write-Output "ALL 9 BEHAVIORAL TESTS PASSED."
    exit 0
}
finally {
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        if ($IsWindows -and (Test-Path -LiteralPath $tempDir)) {
            cmd /c rmdir /s /q "`"$tempDir`"" 2>$null
        }
        if (Test-Path -LiteralPath $tempDir) {
            Write-Warning "Failed to clean up temp test directory: $tempDir"
        }
    }
}
