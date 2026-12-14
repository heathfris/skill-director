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
    # Overlay any uncommitted local edits cleanly (no nested dir)
    foreach ($sub in @("tests", "skills", "sync-agents.ps1")) {
        $src = Join-Path $repoRoot $sub
        $dst = Join-Path $tempDir $sub
        if (Test-Path $src) {
            if (Test-Path $dst) { Remove-Item -Recurse -Force $dst }
            Copy-Item -Recurse -Force $src $dst
        }
    }

    # Configure local git identity inside temp repo so commits work in CI too
    & $gitExe -C $tempDir config user.name "test-runner"
    & $gitExe -C $tempDir config user.email "test@local"

    $dirScript = Join-Path $tempDir "skills\one_skill-director\scripts\director.ps1"
    $lintScript = Join-Path $tempDir "tests\lint.ps1"

    # Test 1: Baseline lint passes
    Write-Output "[TEST 1] Baseline lint.ps1 ..."
    $out = & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir 2>&1
    Assert-True ($LASTEXITCODE -eq 0) "Baseline lint must pass: $($out -join ' | ')"

    # Test 2: -Add local skill (with new series auto-registration)
    Write-Output "[TEST 2] director -Add local skill in new series ..."
    & pwsh -NoProfile -File $dirScript -Add -Skill "dev_json-check" -Summary "校验 JSON 文件语法" -NoSync | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Add failed"
    Assert-True (Test-Path (Join-Path $tempDir "skills\dev_json-check\SKILL.md")) "Added SKILL.md missing"
    Assert-True (Test-Path (Join-Path $tempDir "skills\dev_json-check\agents\openai.yaml")) "Added openai.yaml missing"
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "Lint after -Add failed"

    # Test 3: -Rename skill
    Write-Output "[TEST 3] director -Rename dev_json-check -> dev_json-lint ..."
    & pwsh -NoProfile -File $dirScript -Rename -Skill "dev_json-check" -To "dev_json-lint" -NoSync | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Rename failed"
    Assert-True (-not (Test-Path (Join-Path $tempDir "skills\dev_json-check"))) "Old folder still exists"
    Assert-True (Test-Path (Join-Path $tempDir "skills\dev_json-lint\SKILL.md")) "Renamed SKILL.md missing"
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "Lint after -Rename failed"

    # Test 4: -Remove skill & -Rollback resurrection of deleted external skill
    Write-Output "[TEST 4] director -Remove one_unslop & -Rollback resurrection ..."
    $beforeDelSha = (& $gitExe -C $tempDir rev-parse HEAD).Trim()
    & pwsh -NoProfile -File $dirScript -Remove -Skill "one_unslop" -NoSync | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Remove failed"
    Assert-True (-not (Test-Path (Join-Path $tempDir "skills\one_unslop"))) "Removed wrapper still exists"
    Assert-True (-not (Test-Path (Join-Path $tempDir "upstream\heydamir__unslop\unslop"))) "Removed upstream still exists"

    & pwsh -NoProfile -File $dirScript -Rollback -Skill "one_unslop" -To $beforeDelSha -NoSync | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "-Rollback resurrection failed"
    Assert-True (Test-Path (Join-Path $tempDir "skills\one_unslop\SKILL.md")) "Resurrected wrapper missing"
    Assert-True (Test-Path (Join-Path $tempDir "upstream\heydamir__unslop\unslop\SKILL.md")) "Resurrected upstream missing"
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "Lint after resurrection failed"

    # Test 5: Negative lint test (bad name must fail lint)
    Write-Output "[TEST 5] Negative lint check (invalid skill folder name) ..."
    $badDir = Join-Path $tempDir "skills\BadName"
    New-Item -ItemType Directory -Path $badDir -Force | Out-Null
    & pwsh -NoProfile -File $lintScript -RepoRoot $tempDir | Out-Null
    Assert-True ($LASTEXITCODE -ne 0) "Lint MUST fail on invalid skill name 'BadName'"
    Remove-Item -Recurse -Force $badDir

    Write-Output "ALL 5 BEHAVIORAL TESTS PASSED."
    exit 0
}
finally {
    if (Test-Path $tempDir) {
        cmd /c rmdir /s /q "`"$tempDir`"" 2>$null
    }
}
