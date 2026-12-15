# 通过假的 Godot Windows 命令验证两个入口。用 powershell.exe 或 pwsh.exe -File 运行。
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = Split-Path -Parent $PSScriptRoot
$fixtureRoot = Join-Path $projectRoot "reports/p0-reg-$([Guid]::NewGuid().ToString('N').Substring(0, 10))"
$null = New-Item -ItemType Directory -Path $fixtureRoot
$shellName = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'powershell.exe' } else { 'pwsh.exe' }
$shellPath = Join-Path $PSHOME $shellName
$env:PIXEL_ENTRY_FAKE_SHELL = $shellPath

@'
@echo off
"%PIXEL_ENTRY_FAKE_SHELL%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0fake-godot.ps1" %*
exit /b %ERRORLEVEL%
'@ | Set-Content -LiteralPath (Join-Path $fixtureRoot 'godot.cmd') -Encoding ASCII

@'
$ErrorActionPreference = 'Stop'
if ($PWD.ProviderPath -ne $env:PIXEL_ENTRY_PROJECT) { exit 90 }
if ($args[0] -eq '--version') {
    Write-Output '4.3.stable.fixture'
    exit 0
}
if ($args -contains '--import') {
    if ($env:PIXEL_ENTRY_CASE -eq 'import-failure') { exit 42 }
    exit 0
}
if ($args -contains '--export-release') {
    if ($args[4] -ne 'Windows Desktop' -or $args[5] -ne 'build/windows/PixelGameDemo.exe' -or
        -not (Test-Path -LiteralPath 'build/windows' -PathType Container)) { exit 91 }
    if ($env:PIXEL_ENTRY_CASE -eq 'export-failure') { exit 43 }
    $content = if ($env:PIXEL_ENTRY_CASE -eq 'over-content') { 90000001L } else { 90000000L }
    $writer = [IO.BinaryWriter]::new([IO.File]::Create((Join-Path $PWD $args[5])))
    try {
        $writer.Write([int]0x5a4d)
        $writer.Write([int]0x43504447)
        $writer.BaseStream.Position = 4 + $content - 12
        $writer.Write([long]($content - 12))
        $writer.Write([int]0x43504447)
    } finally { $writer.Dispose() }
    exit 0
}
if ($env:PIXEL_ENTRY_CASE -eq 'test-failure') { exit 100 }
if ($env:PIXEL_ENTRY_CASE -eq 'test-warning') { exit 101 }
if ($env:PIXEL_ENTRY_CASE -in 'missing-report', 'history') { exit 0 }

$reportArg = $args[[Array]::IndexOf($args, '-rd') + 1]
if ($reportArg -notlike 'res://reports/test-*') { exit 92 }
$reportDir = Join-Path $reportArg.Substring('res://'.Length) 'report_1'
$null = New-Item -ItemType Directory -Path $reportDir
$xml = switch ($env:PIXEL_ENTRY_CASE) {
    'invalid-xml' { '<testsuites tests="1">' }
    'zero'        { '<testsuites tests="0"/>' }
    'wrong-root'  { '<other tests="1"/>' }
    'wrong-count' { '<testsuite tests="-1"><testcase name="sample"/></testsuite>' }
    'no-testcase' { '<testsuites tests="1"><testsuite tests="1"/></testsuites>' }
    default       { '<testsuites tests="1"><testsuite tests="1"><testcase name="sample"/></testsuite></testsuites>' }
}
Set-Content -LiteralPath (Join-Path $reportDir 'results.xml') -Value $xml -Encoding UTF8
exit 0
'@ | Set-Content -LiteralPath (Join-Path $fixtureRoot 'fake-godot.ps1') -Encoding ASCII

function Assert-Log([string]$Expected) {
    if (-not $log.Contains($Expected)) {
        throw "$Entry/$Case 缺少日志字段 '$Expected'。见 $($diagnostics.FullName)"
    }
}

function Check-Entry([string]$Entry, [string]$Case, [int]$ExpectedExit, [string[]]$ExpectedLines, [string]$SuiteArg = '', [string]$ExpectedScope = 'full') {
    $project = Join-Path $fixtureRoot "$($Entry[0]) $Case"
    $scriptDir = Join-Path $project 'scripts'
    $null = New-Item -ItemType Directory -Path $scriptDir
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "$Entry.ps1") -Destination $scriptDir
    $env:PIXEL_ENTRY_PROJECT = $project
    $env:PIXEL_ENTRY_CASE = $Case
    if ($Entry -eq 'export_windows') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'measure_windows_content.ps1') -Destination $scriptDir
    }
    $godotPath = Join-Path $fixtureRoot 'godot.cmd'
    $entryArgs = @()
    if ($Case -eq 'missing-godot') {
        $entryArgs = @('-Godot', (Join-Path $fixtureRoot 'absent.exe'))
    } elseif ($Case -ne 'default-path') {
        $entryArgs = @('-Godot', $godotPath)
    }
    if ($SuiteArg) { $entryArgs += @('-Suite', $SuiteArg) }

    # 从项目之外调用，确认入口负责设置 Godot 的工作目录。
    Push-Location -LiteralPath $fixtureRoot
    try {
        $entryPath = Join-Path $scriptDir "$Entry.ps1"
        if ($Case -eq 'history') {
            # 保留一次真实调用入口生成的旧报告，再加入旧版路径的报告。
            $env:PIXEL_ENTRY_CASE = 'valid'
            & $shellPath -NoProfile -ExecutionPolicy Bypass -File $entryPath @entryArgs *> (Join-Path $project 'previous.log')
            if ($LASTEXITCODE -ne 0) { throw "无法生成前一轮报告。见 $project/previous.log" }
            $env:PIXEL_ENTRY_CASE = $Case
            $priorLogs = @(Get-ChildItem -LiteralPath (Join-Path $project 'reports') -Filter 'diagnostics.log' -File -Recurse)
            $legacyDir = Join-Path $project 'reports/report_99'
            $null = New-Item -ItemType Directory -Path $legacyDir
            $priorJUnit = Get-ChildItem -LiteralPath (Join-Path $project 'reports') -Filter 'results.xml' -File -Recurse
            Copy-Item -LiteralPath $priorJUnit.FullName -Destination $legacyDir
        } else {
            $priorLogs = @()
        }
        & $shellPath -NoProfile -ExecutionPolicy Bypass -File $entryPath @entryArgs *> (Join-Path $project 'console.log')
        $actualExit = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if ($actualExit -ne $ExpectedExit) {
        throw "$Entry/$Case 预期退出 $ExpectedExit，实际 $actualExit。见 $project/console.log"
    }

    # R2/R7：run_tests 每轮必须写 UTF-8 无 BOM 的 test_manifest.json，并记录本次范围。
    if ($Entry -eq 'run_tests') {
        $manifestFiles = @(Get-ChildItem -LiteralPath (Join-Path $project 'reports') -Filter 'test_manifest.json' -File -Recurse -ErrorAction SilentlyContinue)
        $expectedManifests = if ($Case -eq 'history') { 2 } else { 1 }
        if ($manifestFiles.Count -ne $expectedManifests) {
            throw "$Entry/$Case 预期 $expectedManifests 份 test_manifest.json，实际 $($manifestFiles.Count)。见 $project"
        }
        foreach ($manifestFile in $manifestFiles) {
            $bytes = [System.IO.File]::ReadAllBytes($manifestFile.FullName)
            if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
                throw "$Entry/$Case 的 test_manifest.json 含 UTF-8 BOM：$($manifestFile.FullName)"
            }
            $manifestJson = Get-Content -Raw -LiteralPath $manifestFile.FullName | ConvertFrom-Json
            if ($manifestJson.schema_version -ne 1) { throw "$Entry/$Case 清单 schema_version 不是 1。" }
            if ($manifestJson.scope -ne $ExpectedScope) {
                throw "$Entry/$Case 清单 scope 预期 '$ExpectedScope'，实际 '$($manifestJson.scope)'。"
            }
            if ($manifestJson.commit_sha -notmatch '^[0-9a-f]{40}$') {
                throw "$Entry/$Case 清单 commit_sha 不是完整 40 位 SHA：$($manifestJson.commit_sha)"
            }
            if ($manifestJson.tree_sha -notmatch '^[0-9a-f]{40}$') {
                throw "$Entry/$Case 清单 tree_sha 不是完整 40 位 SHA：$($manifestJson.tree_sha)"
            }
        }
    }

    $diagnostics = @(Get-ChildItem -LiteralPath (Join-Path $project 'reports') -Filter 'diagnostics.log' -File -Recurse |
        Where-Object { $_.FullName -notin $priorLogs.FullName })
    if ($diagnostics.Count -ne 1) { throw "$Entry/$Case 应有一份当前轮次的日志。" }
    $log = Get-Content -Raw -LiteralPath $diagnostics.FullName
    foreach ($expected in @('os=', 'powershell=', "project_workdir=$project", "entry_exit=$ExpectedExit") + $ExpectedLines) {
        Assert-Log $expected
    }
    if ($Case -notin @('missing-godot', 'missing-suite', 'missing-suite-relative')) {
        Assert-Log "godot_path=$godotPath"
        Assert-Log 'godot_version=4.3.stable.fixture'
        Assert-Log 'version native_exit=0'
    }
    if ($Case -eq 'import-failure' -and $log.Contains('test command=')) {
        throw "导入失败后仍执行了测试。见 $($diagnostics.FullName)"
    }
    Write-Host "PASS $Entry/$Case exit=$actualExit"
}

$previousPath = $env:PATH
$env:PATH = "$fixtureRoot;$previousPath"
try {
    Check-Entry 'run_tests' 'default-path' 0 @('import command=', 'import native_exit=0', 'test command=', 'test native_exit=0', 'junit_tests=1')
    Check-Entry 'run_tests' 'import-failure' 42 @('import native_exit=42')
    Check-Entry 'run_tests' 'test-failure' 100 @('test native_exit=100')
    Check-Entry 'run_tests' 'test-warning' 101 @('test native_exit=101')
    Check-Entry 'run_tests' 'missing-godot' 127 @('godot_path=unavailable', 'godot_version=unavailable')
    Check-Entry 'run_tests' 'missing-suite' 1 @('suite_exists=false', '指定的测试套件不存在') -SuiteArg 'res://tests/nonexistent_suite.gd' -ExpectedScope 'res://tests/nonexistent_suite.gd'
    Check-Entry 'run_tests' 'missing-suite-relative' 1 @('suite_exists=false', '指定的测试套件不存在') -SuiteArg 'tests/nonexistent_suite.gd' -ExpectedScope 'res://tests/nonexistent_suite.gd'
    foreach ($case in 'missing-report', 'invalid-xml', 'zero', 'wrong-root', 'wrong-count', 'no-testcase', 'history') {
        Check-Entry 'run_tests' $case 1 @('test native_exit=0', 'JUnit 校验失败')
    }
    Check-Entry 'export_windows' 'valid' 0 @('export command=', 'export native_exit=0', 'artifact=', 'build_info=', 'content_bytes=90000000', 'headroom_bytes=0')
    Check-Entry 'export_windows' 'over-content' 1 @('content_bytes=90000001')
    Check-Entry 'export_windows' 'export-failure' 43 @('export native_exit=43')
    Check-Entry 'export_windows' 'missing-godot' 127 @('godot_path=unavailable', 'godot_version=unavailable')
} finally {
    $env:PATH = $previousPath
}
Write-Host "证据目录 $fixtureRoot"
