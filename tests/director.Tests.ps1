#Requires -Version 7.0
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$gitCmd = Get-Command git -ErrorAction SilentlyContinue
$gitExe = if ($gitCmd) {
    $gitCmd.Source
} elseif (Test-Path "C:\Program Files\Git\cmd\git.exe") {
    "C:\Program Files\Git\cmd\git.exe"
} elseif (Test-Path "F:\Backend\Git\Git\cmd\git.exe") {
    "F:\Backend\Git\Git\cmd\git.exe"
} else {
    throw "git not found"
}

$tempBase = [System.IO.Path]::GetTempPath()
$runTag = [guid]::NewGuid().ToString("N")
$tempDir = Join-Path $tempBase ("sd_test_" + $runTag)
$wildTempDir = Join-Path $tempBase ("sd_wild_" + $runTag)
$syncAgentsRoot = Join-Path $tempBase ("sd_agents_" + $runTag)
$miniLintDir = Join-Path $tempBase ("sd_minilint_" + $runTag)
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$utf8WithBom = [System.Text.UTF8Encoding]::new($true)

function Assert-True([bool]$Cond, [string]$Msg) {
    if (-not $Cond) { throw "ASSERTION FAILED: $Msg" }
}

function Write-Utf8Lf([string]$Path, [string]$Content) {
    $norm = ($Content -replace "`r`n", "`n" -replace "`r", "`n")
    [System.IO.File]::WriteAllText($Path, $norm, $utf8NoBom)
}

function Invoke-GitChecked {
    param([string[]]$GitArgs, [string]$Dir = $tempDir)
    $out = & $gitExe -C $Dir @GitArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "git $($GitArgs -join ' ') failed (exit $LASTEXITCODE): $(($out | ForEach-Object { "$_" }) -join "`n")"
    }
    return , @($out | ForEach-Object { "$_" })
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

function Remove-TempSafe([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
    if ($IsWindows -and (Test-Path -LiteralPath $Path)) {
        cmd /c rmdir /s /q "`"$Path`"" 2>$null
    }
    if (Test-Path -LiteralPath $Path) {
        Write-Warning "Failed to clean up temp directory: $Path"
    }
}

try {
    Write-Output "=== Setting up isolated test repo at $tempDir ==="
    & $gitExe clone --quiet $repoRoot $tempDir
    if ($LASTEXITCODE -ne 0) { throw "git clone failed (exit $LASTEXITCODE)" }

    # Ensure sandbox is on a real branch (CI actions/checkout leaves HEAD detached)
    [void](Invoke-GitChecked -GitArgs @("checkout", "--quiet", "-B", "main"))

    # Overlay live working tree cleanly (including README.md, upstream, and repo config)
    foreach ($sub in @("tests", "skills", "upstream", "sync-agents.ps1", "README.md", ".gitattributes", ".gitignore", ".github")) {
        $src = Join-Path $repoRoot $sub
        $dst = Join-Path $tempDir $sub
        if (Test-Path -LiteralPath $src) {
            if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
            Copy-Item -Recurse -Force $src $dst
        }
    }

    [void](Invoke-GitChecked -GitArgs @("config", "user.name", "test-runner"))
    [void](Invoke-GitChecked -GitArgs @("config", "user.email", "test@local"))

    # Commit overlaid working-tree edits once as a clean baseline so action commits only contain their own changes
    $dirty = Invoke-GitChecked -GitArgs @("status", "--porcelain")
    if ($dirty.Count -gt 0 -and ($dirty -join "").Trim() -ne "") {
        [void](Invoke-GitChecked -GitArgs @("add", "-A"))
        [void](Invoke-GitChecked -GitArgs @("commit", "--quiet", "-m", "test: baseline"))
    }

    $dirScript   = [System.IO.Path]::Combine($tempDir, "skills", "one_skill-director", "scripts", "director.ps1")
    $lintScript  = [System.IO.Path]::Combine($tempDir, "tests", "lint.ps1")
    $syncScript  = Join-Path $tempDir "sync-agents.ps1"
    $sourcesPath = [System.IO.Path]::Combine($tempDir, "skills", "one_skill-director", "sources.json")
    $readmePath  = Join-Path $tempDir "README.md"

    # Test 1: Baseline lint (includes strict wrapper purity, BOM/CRLF, and schema gates)
    Write-Output "[TEST 1] Baseline lint.ps1 ..."
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -Label "Baseline lint")

    # Test 2: -Add local skill in synthetic collision-free series (director.ps1 runs lint internally)
    Write-Output "[TEST 2] director -Add local skill in synthetic series ..."
    [void](Invoke-Script -File $dirScript -ArgList @("-Add", "-Skill", "zzztest_json-check", "-Summary", "校验 JSON 文件语法", "-NoSync", "-LocalOnly") -Label "-Add")
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-check", "SKILL.md"))) "Added SKILL.md missing"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-check", "agents", "openai.yaml"))) "Added openai.yaml missing"
    Assert-True ((Get-Content -Raw -Encoding UTF8 $readmePath) -match [regex]::Escape('[`zzztest_json-check`](skills/zzztest_json-check/SKILL.md)')) "README.md missing added skill"

    # Test 3: Same-series -Rename & README cleanup
    Write-Output "[TEST 3] director -Rename zzztest_json-check -> zzztest_json-lint ..."
    [void](Invoke-Script -File $dirScript -ArgList @("-Rename", "-Skill", "zzztest_json-check", "-To", "zzztest_json-lint", "-NoSync", "-LocalOnly") -Label "Same-series -Rename")
    Assert-True (-not (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-check")))) "Old folder still exists"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-lint", "SKILL.md"))) "Renamed SKILL.md missing"
    $readmeAfterRename = Get-Content -Raw -Encoding UTF8 $readmePath
    Assert-True ($readmeAfterRename -notmatch [regex]::Escape('zzztest_json-check')) "README.md still references old name after -Rename"
    Assert-True ($readmeAfterRename -match [regex]::Escape('[`zzztest_json-lint`](skills/zzztest_json-lint/SKILL.md)')) "README.md missing new name after -Rename"

    # Test 4: Cross-series -Rename auto-registers new series in sources.json
    Write-Output "[TEST 4] director cross-series -Rename zzztest_json-lint -> zzzother_json-lint ..."
    [void](Invoke-Script -File $dirScript -ArgList @("-Rename", "-Skill", "zzztest_json-lint", "-To", "zzzother_json-lint", "-NoSync", "-LocalOnly") -Label "Cross-series -Rename")
    Assert-True (-not (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_json-lint")))) "Old cross-series folder still exists"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "SKILL.md"))) "Cross-series renamed SKILL.md missing"
    $cfgAfterCross = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
    Assert-True (@($cfgAfterCross.series.PSObject.Properties | ForEach-Object Name) -contains "zzzother") "Cross-series -Rename did not auto-register 'zzzother' in sources.json.series"

    # Test 5: -Rollback removes extra files added after target commit
    Write-Output "[TEST 5] director -Rollback removes files added after target commit ..."
    $shaBeforeExtra = (Invoke-GitChecked -GitArgs @("rev-parse", "HEAD"))[0].Trim()
    $extraFile = [System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "extra.md")
    Write-Utf8Lf -Path $extraFile -Content "temporary file`n"
    [void](Invoke-GitChecked -GitArgs @("add", "-A"))
    [void](Invoke-GitChecked -GitArgs @("commit", "--quiet", "-m", "test: add extra.md"))

    [void](Invoke-Script -File $dirScript -ArgList @("-Rollback", "-Skill", "zzzother_json-lint", "-To", $shaBeforeExtra, "-NoSync", "-LocalOnly") -Label "-Rollback extra.md")
    Assert-True (-not (Test-Path -LiteralPath $extraFile)) "Rollback left behind extra.md added after target commit"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "SKILL.md"))) "Rollback removed original SKILL.md"

    # Test 6: -Remove external skill & -Rollback resurrection (dynamically resolved from sources.json)
    $cfgNow = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
    $extProp = $cfgNow.external_skills.PSObject.Properties | Select-Object -First 1
    Assert-True ($null -ne $extProp) "Expected at least one external skill in sources.json"
    $extName = $extProp.Name
    $extUpParts = @($tempDir) + @($extProp.Value.upstream_dir -split '[/\\]' | Where-Object { $_ -ne '' })
    $extUpAbs = [System.IO.Path]::Combine([string[]]$extUpParts)

    Write-Output "[TEST 6] director -Remove $extName & -Rollback resurrection ..."
    $beforeDelSha = (Invoke-GitChecked -GitArgs @("rev-parse", "HEAD"))[0].Trim()
    [void](Invoke-Script -File $dirScript -ArgList @("-Remove", "-Skill", $extName, "-NoSync", "-LocalOnly") -Label "-Remove $extName")
    Assert-True (-not (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", $extName)))) "Removed wrapper still exists"
    Assert-True (-not (Test-Path -LiteralPath $extUpAbs)) "Removed upstream still exists"

    [void](Invoke-Script -File $dirScript -ArgList @("-Rollback", "-Skill", $extName, "-To", $beforeDelSha, "-NoSync", "-LocalOnly") -Label "-Rollback resurrection $extName")
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", $extName, "SKILL.md"))) "Resurrected wrapper missing"
    Assert-True (Test-Path (Join-Path $extUpAbs "SKILL.md")) "Resurrected upstream missing"

    # Test 7: -Add -FromPath adopting a synthetic wild skill & auto-extracting Summary
    Write-Output "[TEST 7] director -Add -FromPath wild skill adoption ..."
    $wildSkillDir = Join-Path $wildTempDir "my-wild-tool"
    New-Item -ItemType Directory -Path $wildSkillDir -Force | Out-Null
    Write-Utf8Lf -Path (Join-Path $wildSkillDir "SKILL.md") -Content "---`nname: my-wild-tool`ndescription: >-`n  Adopted wild helper for offline verification`n---`n`n# my-wild-tool`n`nBody text.`n"
    Write-Utf8Lf -Path (Join-Path $wildSkillDir "notes.txt") -Content "asset payload`n"

    [void](Invoke-Script -File $dirScript -ArgList @("-Add", "-Skill", "zzztest_wild-adopt", "-FromPath", $wildSkillDir, "-NoSync", "-LocalOnly") -Label "-Add -FromPath")
    $adoptedMdPath = [System.IO.Path]::Combine($tempDir, "skills", "zzztest_wild-adopt", "SKILL.md")
    Assert-True (Test-Path -LiteralPath $adoptedMdPath) "Adopted SKILL.md missing"
    Assert-True (Test-Path ([System.IO.Path]::Combine($tempDir, "skills", "zzztest_wild-adopt", "notes.txt"))) "Adopted asset notes.txt missing"
    Assert-True ((Get-Content -Raw -Encoding UTF8 $adoptedMdPath) -match '(?m)^name:\s*zzztest_wild-adopt\s*$') "Adopted SKILL.md frontmatter name was not rewritten"
    $cfgAfterAdopt = Get-Content -Raw -Encoding UTF8 $sourcesPath | ConvertFrom-Json
    Assert-True ($cfgAfterAdopt.local_skills."zzztest_wild-adopt".summary -match 'Adopted wild helper') "Expected -Add -FromPath to auto-extract summary from SKILL.md"

    # Test 8: -History, -Diff, option-injection rejection, conflicting flags & self-protection
    Write-Output "[TEST 8] -History, -Diff, option-injection, conflicting flags & self-protection ..."
    $histOut = Invoke-Script -File $dirScript -ArgList @("-History", "-Skill", "zzztest_wild-adopt", "-Limit", "2") -Label "-History"
    Assert-True ($histOut -match 'GIT HISTORY') "-History output missing header"
    $diffOut = Invoke-Script -File $dirScript -ArgList @("-Diff", "-Skill", "zzztest_wild-adopt") -Label "-Diff"
    Assert-True ($diffOut -match 'GIT DIFF SUMMARY') "-Diff output missing header"
    [void](Invoke-Script -File $dirScript -ArgList @("-Diff", "-From", "--output=bad") -ExpectFail -Label "-Diff option injection")

    $headBeforeGuard = (Invoke-GitChecked -GitArgs @("rev-parse", "HEAD"))[0].Trim()
    [void](Invoke-Script -File $dirScript -ArgList @("-CheckOnly", "-Update", "-NoSync", "-LocalOnly") -ExpectFail -Label "Conflicting flags")
    [void](Invoke-Script -File $dirScript -ArgList @("-Remove", "-Skill", "one_skill-director", "-NoSync", "-LocalOnly") -ExpectFail -Label "Self-protection -Remove")
    Assert-True (((Invoke-GitChecked -GitArgs @("rev-parse", "HEAD"))[0].Trim()) -eq $headBeforeGuard) "Rejected guard commands mutated HEAD"
    Assert-True (((Invoke-GitChecked -GitArgs @("status", "--porcelain")) -join "").Trim() -eq "") "Rejected guard commands left dirty working tree"

    # Test 9: -Doctor offline checks ([LIGHT], [UNVERIFIED], [BROKEN] exit != 0)
    Write-Output "[TEST 9] director -Doctor offline runtime checks ..."
    $docLight = Invoke-Script -File $dirScript -ArgList @("-Doctor", "-Skill", "zzztest_wild-adopt") -Label "-Doctor [LIGHT]"
    Assert-True ($docLight -match '\[LIGHT\]') "Expected [LIGHT] for skill without runtime"

    $origSourcesRaw = Get-Content -Raw -Encoding UTF8 $sourcesPath
    try {
        $docCfg = $origSourcesRaw | ConvertFrom-Json
        $docCfg.local_skills."zzztest_wild-adopt" | Add-Member -NotePropertyName "runtime" -NotePropertyValue ([PSCustomObject]@{
            dir     = $tempDir
            requires = "test runtime"
            verify  = ""
            install = "n/a"
        }) -Force
        Write-Utf8Lf -Path $sourcesPath -Content (($docCfg | ConvertTo-Json -Depth 10) + "`n")
        $docUnv = Invoke-Script -File $dirScript -ArgList @("-Doctor", "-Skill", "zzztest_wild-adopt") -Label "-Doctor [UNVERIFIED]"
        Assert-True ($docUnv -match '\[UNVERIFIED\]') "Expected [UNVERIFIED] for empty verify command"

        $docCfg.local_skills."zzztest_wild-adopt".runtime.verify = "exit 1"
        Write-Utf8Lf -Path $sourcesPath -Content (($docCfg | ConvertTo-Json -Depth 10) + "`n")
        $docBroken = Invoke-Script -File $dirScript -ArgList @("-Doctor", "-Skill", "zzztest_wild-adopt") -ExpectFail -Label "-Doctor [BROKEN]"
        Assert-True ($docBroken -match '\[BROKEN\]') "Expected [BROKEN] output on failing verify command"
    } finally {
        Write-Utf8Lf -Path $sourcesPath -Content $origSourcesRaw
    }

    # Test 10: Real isolated sync-agents.ps1 suite (copy, junction, idempotency, dangling, collision, corrupt/malicious manifest, rewrite)
    Write-Output "[TEST 10] Isolated sync-agents.ps1 full behavioral suite ..."
    $copyParent = Join-Path $syncAgentsRoot "copy_parent"
    $juncParent = Join-Path $syncAgentsRoot "junc_parent"
    $copyTarget = Join-Path $copyParent "skills"
    $juncTarget = Join-Path $juncParent "skills"
    New-Item -ItemType Directory -Path $copyParent, $juncParent -Force | Out-Null

    $expectedSkillCount = @(Get-ChildItem -LiteralPath (Join-Path $tempDir "skills") -Directory).Count
    $origSourcesForSync = Get-Content -Raw -Encoding UTF8 $sourcesPath
    try {
        $syncCfg = $origSourcesForSync | ConvertFrom-Json
        $syncCfg.agent_targets = [PSCustomObject]@{
            test_copy = [PSCustomObject]@{ path = $copyTarget; mode = "copy";     enabled = $true }
            test_junc = [PSCustomObject]@{ path = $juncTarget; mode = "junction"; enabled = $true }
        }
        Write-Utf8Lf -Path $sourcesPath -Content (($syncCfg | ConvertTo-Json -Depth 10) + "`n")

        # 10a. Initial sync + UPSTREAM_ENTRY_START path rewrite
        $sync1 = Invoke-Script -File $syncScript -Label "sync-agents initial"
        Assert-True ($sync1 -match "\[OK\] test_copy \(copy\): $expectedSkillCount updated, 0 unchanged") "Unexpected initial copy output: $sync1"
        Assert-True ($sync1 -match "\[OK\] test_junc \(junction\): $expectedSkillCount updated, 0 unchanged") "Unexpected initial junction output: $sync1"
        $copyManifestPath = Join-Path $copyTarget ".skill-director-managed.json"
        $juncManifestPath = Join-Path $juncTarget ".skill-director-managed.json"
        Assert-True (Test-Path -LiteralPath $copyManifestPath) "Copy manifest missing"
        Assert-True (Test-Path -LiteralPath $juncManifestPath) "Junction manifest missing"
        $copyMan = Get-Content -Raw -Encoding UTF8 $copyManifestPath | ConvertFrom-Json
        Assert-True ($copyMan.repo_root -eq $tempDir) "Manifest repo_root mismatch"
        Assert-True (@($copyMan.managed).Count -eq $expectedSkillCount) "Manifest managed count mismatch"
        $extMdRewritten = Get-Content -Raw -Encoding UTF8 ([System.IO.Path]::Combine($tempDir, "skills", $extName, "SKILL.md"))
        Assert-True ($extMdRewritten.Contains($tempDir)) "sync-agents.ps1 did not rewrite UPSTREAM_ENTRY_START path to sandbox repoRoot"

        # 10b. Idempotent second sync
        $sync2 = Invoke-Script -File $syncScript -Label "sync-agents idempotent"
        Assert-True ($sync2 -match "\[OK\] test_copy \(copy\): 0 updated, $expectedSkillCount unchanged") "Copy sync not idempotent: $sync2"
        Assert-True ($sync2 -match "\[OK\] test_junc \(junction\): 0 updated, $expectedSkillCount unchanged") "Junction sync not idempotent: $sync2"

        # 10c. Dangling junction prune & replace
        $linkType = if ($IsWindows) { "Junction" } else { "SymbolicLink" }
        $deadTarget1 = Join-Path $syncAgentsRoot "dead_target_1"
        $deadTarget2 = Join-Path $syncAgentsRoot "dead_target_2"
        New-Item -ItemType Directory -Path $deadTarget1, $deadTarget2 -Force | Out-Null

        $danglingStale = Join-Path $juncTarget "zzz_dangling-stale"
        New-Item -ItemType $linkType -Path $danglingStale -Target $deadTarget1 | Out-Null
        Remove-Item -LiteralPath $deadTarget1 -Recurse -Force

        $juncMan = Get-Content -Raw -Encoding UTF8 $juncManifestPath | ConvertFrom-Json
        $juncMan.managed = @($juncMan.managed) + @("zzz_dangling-stale")
        Write-Utf8Lf -Path $juncManifestPath -Content (($juncMan | ConvertTo-Json -Depth 5) + "`n")

        $activeJunc = Join-Path $juncTarget "zzzother_json-lint"
        [System.IO.Directory]::Delete($activeJunc, $false)
        New-Item -ItemType $linkType -Path $activeJunc -Target $deadTarget2 | Out-Null
        Remove-Item -LiteralPath $deadTarget2 -Recurse -Force

        [void](Invoke-Script -File $syncScript -ArgList @("-Agents", "test_junc") -Label "sync-agents dangling cleanup")
        Assert-True ($null -eq (Get-Item -LiteralPath $danglingStale -Force -ErrorAction SilentlyContinue)) "Dangling stale junction was not pruned"
        Assert-True (Test-Path -LiteralPath (Join-Path $activeJunc "SKILL.md")) "Dangling active junction was not replaced with valid link"

        # 10d. Unmanaged colliding skill skip guard & -ForceOverwrite
        $collideDir = Join-Path $copyTarget "zzzother_json-lint"
        Remove-Item -LiteralPath $collideDir -Recurse -Force
        New-Item -ItemType Directory -Path $collideDir -Force | Out-Null
        $userKeepFile = Join-Path $collideDir "USER_KEEP.txt"
        Write-Utf8Lf -Path $userKeepFile -Content "keep me`n"
        $copyMan2 = Get-Content -Raw -Encoding UTF8 $copyManifestPath | ConvertFrom-Json
        $copyMan2.managed = @($copyMan2.managed | Where-Object { $_ -ne "zzzother_json-lint" })
        Write-Utf8Lf -Path $copyManifestPath -Content (($copyMan2 | ConvertTo-Json -Depth 5) + "`n")

        $collideOut = Invoke-Script -File $syncScript -ArgList @("-Agents", "test_copy") -Label "sync-agents collision guard"
        Assert-True (Test-Path -LiteralPath $userKeepFile) "Collision guard overwrote unmanaged user skill!"
        Assert-True ($collideOut -match '1 skipped') "Expected 1 skipped in collision output: $collideOut"

        [void](Invoke-Script -File $syncScript -ArgList @("-Agents", "test_copy", "-ForceOverwrite") -Label "sync-agents -ForceOverwrite")
        Assert-True (-not (Test-Path -LiteralPath $userKeepFile)) "-ForceOverwrite did not replace colliding dir"
        Assert-True (Test-Path -LiteralPath (Join-Path $collideDir "SKILL.md")) "-ForceOverwrite missing synced SKILL.md"

        # 10e. Corrupt manifest preserved & malicious manifest entry ("..") safely rejected
        Write-Utf8Lf -Path $copyManifestPath -Content "{ corrupt json"
        [void](Invoke-Script -File $syncScript -ArgList @("-Agents", "test_copy") -Label "sync-agents corrupt manifest")
        Assert-True ((Get-Content -Raw -Encoding UTF8 $copyManifestPath) -eq "{ corrupt json") "Corrupt manifest was silently overwritten"
        Assert-True (Test-Path -LiteralPath (Join-Path $copyTarget "one_skill-director")) "Skills were deleted during corrupt manifest sync"

        $juncManBad = Get-Content -Raw -Encoding UTF8 $juncManifestPath | ConvertFrom-Json
        $juncManBad.managed = @("..", "") + @($juncManBad.managed)
        Write-Utf8Lf -Path $juncManifestPath -Content (($juncManBad | ConvertTo-Json -Depth 5) + "`n")
        [void](Invoke-Script -File $syncScript -ArgList @("-Agents", "test_junc") -Label "sync-agents malicious manifest guard")
        Assert-True (Test-Path -LiteralPath $juncParent) "Malicious '..' manifest entry deleted parent directory!"
        Assert-True (Test-Path -LiteralPath $juncTarget) "Malicious '' manifest entry deleted target directory!"

        # 10f. Unknown -Agents rejection, comma-separated -Agents & -DryRun
        [void](Invoke-Script -File $syncScript -ArgList @("-Agents", "nonexistent_agent", "-DryRun") -ExpectFail -Label "sync-agents unknown agent")
        [void](Invoke-Script -File $syncScript -ArgList @("-Agents", "test_copy,test_junc", "-DryRun") -Label "sync-agents comma-separated -Agents")
        [void](Invoke-Script -File $syncScript -ArgList @("-DryRun") -Label "sync-agents -DryRun")
    } finally {
        Write-Utf8Lf -Path $sourcesPath -Content $origSourcesForSync
    }

    # Test 11: Negative & edge-case lint.ps1 checks
    Write-Output "[TEST 11] Negative & edge-case lint checks ..."

    # 11a. Invalid skill folder name
    $badDir = [System.IO.Path]::Combine($tempDir, "skills", "BadName")
    New-Item -ItemType Directory -Path $badDir -Force | Out-Null
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint invalid folder name")
    Remove-Item -LiteralPath $badDir -Recurse -Force

    # 11b. Wrapper fenced code block (~~~pwsh) & 11c. Missing UPSTREAM_ENTRY_END
    $extMd = [System.IO.Path]::Combine($tempDir, "skills", $extName, "SKILL.md")
    $origExtMd = Get-Content -Raw -Encoding UTF8 $extMd
    Write-Utf8Lf -Path $extMd -Content ($origExtMd + "`n~~~pwsh`necho leak`n~~~`n")
    $fenceOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint wrapper code fence"
    Assert-True ($fenceOut -match 'fenced code block') "Expected fenced code block failure: $fenceOut"
    Write-Utf8Lf -Path $extMd -Content ($origExtMd -replace '<!-- UPSTREAM_ENTRY_END -->', '')
    $endOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint missing UPSTREAM_ENTRY_END"
    Assert-True ($endOut -match 'UPSTREAM_ENTRY_START/END') "Expected UPSTREAM_ENTRY_START/END failure: $endOut"
    Write-Utf8Lf -Path $extMd -Content $origExtMd

    # 11d. Stale README skill entry
    $origReadme = Get-Content -Raw -Encoding UTF8 $readmePath
    Write-Utf8Lf -Path $readmePath -Content ($origReadme + "`n| [``zzzghost_stale``](skills/zzzghost_stale/SKILL.md) | ``zzzghost_stale`` | 本地自建 | stale | Local | — |`n")
    $staleOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint stale README entry"
    Assert-True ($staleOut -match 'zzzghost_stale') "Expected stale README skill failure: $staleOut"
    Write-Utf8Lf -Path $readmePath -Content $origReadme

    # 11e. Invalid openai.yaml (raw tab checked separately from bad YAML escaping)
    $testYaml = [System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "agents", "openai.yaml")
    $origTestYaml = Get-Content -Raw -Encoding UTF8 $testYaml
    Write-Utf8Lf -Path $testYaml -Content "interface:`n`tdisplay_name: `"zzzother_json-lint`"`n  short_description: `"ok`"`n"
    $yamlTabOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint openai.yaml raw tab"
    Assert-True ($yamlTabOut -match 'raw tab') "Expected raw tab failure: $yamlTabOut"
    Write-Utf8Lf -Path $testYaml -Content "interface:`n  display_name: `"zzzother_json-lint`"`n  short_description: `"bad \path`"`n"
    $yamlEscOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint openai.yaml invalid escape"
    Assert-True ($yamlEscOut -match 'double-quoted escaping') "Expected YAML escaping failure: $yamlEscOut"
    Write-Utf8Lf -Path $testYaml -Content $origTestYaml

    # 11f. Empty top-level orphan upstream/empty__repo
    $emptyUp = [System.IO.Path]::Combine($tempDir, "upstream", "empty__repo")
    New-Item -ItemType Directory -Path $emptyUp -Force | Out-Null
    $upOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint empty top-level orphan upstream"
    Assert-True ($upOut -match 'empty__repo') "Expected orphan upstream failure: $upOut"
    Remove-Item -LiteralPath $emptyUp -Recurse -Force

    # 11g. UTF-8 BOM rejection
    $bomTarget = [System.IO.Path]::Combine($tempDir, "skills", "zzzother_json-lint", "SKILL.md")
    $origBomTarget = Get-Content -Raw -Encoding UTF8 $bomTarget
    [System.IO.File]::WriteAllText($bomTarget, $origBomTarget, $utf8WithBom)
    $bomOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint UTF-8 BOM rejection"
    Assert-True ($bomOut -match 'UTF-8 BOM') "Expected UTF-8 BOM failure: $bomOut"
    Write-Utf8Lf -Path $bomTarget -Content $origBomTarget

    # 11h. Shell metacharacter & newline injection in runtime.verify rejection
    $origSrcMeta = Get-Content -Raw -Encoding UTF8 $sourcesPath
    $badMetaCfg = $origSrcMeta | ConvertFrom-Json
    $badMetaCfg.local_skills."zzzother_json-lint" | Add-Member -NotePropertyName "runtime" -NotePropertyValue ([PSCustomObject]@{
        dir     = $tempDir
        requires = "bad"
        verify  = "echo ok && whoami"
        install = "n/a"
    }) -Force
    Write-Utf8Lf -Path $sourcesPath -Content (($badMetaCfg | ConvertTo-Json -Depth 10) + "`n")
    $metaOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint runtime.verify shell metachar rejection"
    Assert-True ($metaOut -match 'metacharacter') "Expected runtime.verify metacharacter failure: $metaOut"
    $badMetaCfg.local_skills."zzzother_json-lint".runtime.verify = "echo ok`nwhoami"
    Write-Utf8Lf -Path $sourcesPath -Content (($badMetaCfg | ConvertTo-Json -Depth 10) + "`n")
    $nlOut = Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $tempDir) -ExpectFail -Label "Lint runtime.verify newline injection rejection"
    Assert-True ($nlOut -match 'metacharacter') "Expected runtime.verify newline metacharacter failure: $nlOut"
    Write-Utf8Lf -Path $sourcesPath -Content $origSrcMeta

    # 11i. Empty external_skills: {} passes cleanly (no @($null) crash)
    $miniSkillDir = [System.IO.Path]::Combine($miniLintDir, "skills", "one_skill-director")
    $miniAgentsDir = Join-Path $miniSkillDir "agents"
    New-Item -ItemType Directory -Path $miniAgentsDir -Force | Out-Null
    $miniSources = [ordered]@{
        version         = 2
        series          = @{ one = @{ title = "one"; description = "one" } }
        agent_targets   = @{ codex = @{ path = "~/.codex/skills"; mode = "junction"; enabled = $true } }
        local_skills    = @{ "one_skill-director" = @{ series = "one"; summary = "Minimal local skill for empty external test" } }
        external_skills = @{}
    }
    Write-Utf8Lf -Path (Join-Path $miniSkillDir "sources.json") -Content (($miniSources | ConvertTo-Json -Depth 6) + "`n")
    Write-Utf8Lf -Path (Join-Path $miniSkillDir "SKILL.md") -Content "---`nname: one_skill-director`ndescription: Minimal local skill`n---`n`n# one_skill-director`n"
    Write-Utf8Lf -Path (Join-Path $miniAgentsDir "openai.yaml") -Content "interface:`n  display_name: `"one_skill-director`"`n  short_description: `"Minimal local skill for empty external test`"`n"
    Write-Utf8Lf -Path (Join-Path $miniLintDir "README.md") -Content "# Mini`n`n| [``one_skill-director``](skills/one_skill-director/SKILL.md) | ``one_skill-director`` | 本地自建 | Minimal | Local | — |`n"
    [void](Invoke-Script -File $lintScript -ArgList @("-RepoRoot", $miniLintDir) -Label "Lint empty external_skills: {}")

    Write-Output "ALL 11 BEHAVIORAL TEST GROUPS PASSED."
    exit 0
}
finally {
    Remove-TempSafe $tempDir
    Remove-TempSafe $wildTempDir
    Remove-TempSafe $syncAgentsRoot
    Remove-TempSafe $miniLintDir
}
