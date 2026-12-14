$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$gitCmd = Get-Command git -ErrorAction SilentlyContinue
$gitExe = if ($gitCmd) { $gitCmd.Source } elseif (Test-Path "F:\Backend\Git\Git\cmd\git.exe") { "F:\Backend\Git\Git\cmd\git.exe" } else { throw "git not found" }

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("sd_test_" + [guid]::NewGuid().ToString("N"))

function Assert-True([bool]$cond, [string]$msg) {
    if (-not $cond) { throw "ASSERTION FAILED: $msg" }
}

try {
    Write-Output "=== Setting up isolated test repo at $tempDir ==="
    & $gitExe clone --quiet $repoRoot $tempDir
    if ($LASTEXITCODE -ne 0) { throw "git clone failed" }

    # Overlay live working tree cleanly (including README.md and upstream)
    foreach ($sub in @("tests", "skills", "upstream", "sync-agents.ps1", "README.md")) {
        $src = Join-Path $repoRoot $sub
        $dst = Join-Path $tempDir $sub
        if (Test-Path $src) {
            if (Test-Path $dst) { Remove-Item -Recurse -Force $dst }
            Copy-Item -Recurse -Force $src $dst
        }
    }

    & $gitExe -C $tempDir config user.name "test-runner"
    & $gitExe -C $tempDir config user.email "test@local"

    $dirScript = Join-Path $tempDir "skills\one_skill-director\scripts\director.ps1"
    $lintScript = Join-Path $tempDir "tests\lint.ps1"

    # Test 1: Baseline lint (includes strict wrapper purity by default)
    Write-Output "[TEST 1] Baseline lint.ps1 ..."
    $out = & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir 2>&1
    Assert-True ($LASTEXITCODE -eq 0) "Baseline lint must pass: $($out -join ' | ')"

    # Test 2: -Add local skill in synthetic collision-free series
    Write-Output "[TEST 2] director -Add local skill in synthetic series ..."
    & pwsh -NoProfile -File $dirScript -Add -Skill "zzztest_json-check" -Summary "校验 JSON 文件语法" -NoSync -LocalOnly | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Add failed"
    Assert-True (Test-Path (Join-Path $tempDir "skills\zzztest_json-check\SKILL.md")) "Added SKILL.md missing"
    Assert-True (Test-Path (Join-Path $tempDir "skills\zzztest_json-check\agents\openai.yaml")) "Added openai.yaml missing"
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "Lint after -Add failed"

    # Test 3: -Rename skill
    Write-Output "[TEST 3] director -Rename zzztest_json-check -> zzztest_json-lint ..."
    & pwsh -NoProfile -File $dirScript -Rename -Skill "zzztest_json-check" -To "zzztest_json-lint" -NoSync -LocalOnly | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Rename failed"
    Assert-True (-not (Test-Path (Join-Path $tempDir "skills\zzztest_json-check"))) "Old folder still exists"
    Assert-True (Test-Path (Join-Path $tempDir "skills\zzztest_json-lint\SKILL.md")) "Renamed SKILL.md missing"
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "Lint after -Rename failed"

    # Test 4: -Remove external skill & -Rollback resurrection
    Write-Output "[TEST 4] director -Remove one_unslop & -Rollback resurrection ..."
    $beforeDelSha = (& $gitExe -C $tempDir rev-parse HEAD).Trim()
    & pwsh -NoProfile -File $dirScript -Remove -Skill "one_unslop" -NoSync -LocalOnly | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Remove failed"
    Assert-True (-not (Test-Path (Join-Path $tempDir "skills\one_unslop"))) "Removed wrapper still exists"
    Assert-True (-not (Test-Path (Join-Path $tempDir "upstream\heydamir__unslop\unslop"))) "Removed upstream still exists"

    & pwsh -NoProfile -File $dirScript -Rollback -Skill "one_unslop" -To $beforeDelSha -NoSync -LocalOnly | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Rollback resurrection failed"
    Assert-True (Test-Path (Join-Path $tempDir "skills\one_unslop\SKILL.md")) "Resurrected wrapper missing"
    Assert-True (Test-Path (Join-Path $tempDir "upstream\heydamir__unslop\unslop\SKILL.md")) "Resurrected upstream missing"
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "Lint after resurrection failed"

    # Test 5: Negative lint test (invalid skill name MUST fail)
    Write-Output "[TEST 5] Negative lint check (invalid skill folder name) ..."
    $badDir = Join-Path $tempDir "skills\BadName"
    New-Item -ItemType Directory -Path $badDir -Force | Out-Null
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -ne 0) "Lint MUST fail on invalid skill name 'BadName'"
    Remove-Item -Recurse -Force $badDir

    # Test 6: Negative lint test (wrapper with fenced CLI block MUST fail purity check)
    Write-Output "[TEST 6] Negative lint check (wrapper CLI fence violation) ..."
    $reaMd = Join-Path $tempDir "skills\one_rea\SKILL.md"
    $origRea = Get-Content -Raw -Encoding UTF8 $reaMd
    Add-Content -Encoding UTF8 -Path $reaMd -Value "`n``````powershell`nrea --version`n``````"
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -ne 0) "Lint MUST fail when external wrapper embeds CLI code fence"
    [System.IO.File]::WriteAllText($reaMd, $origRea, (New-Object System.Text.UTF8Encoding $false))

    Write-Output "ALL 6 BEHAVIORAL TESTS PASSED."
    exit 0
}
finally {
    if (Test-Path $tempDir) {
        cmd /c rmdir /s /q "`"$tempDir`"" 2>$null
    }
}
