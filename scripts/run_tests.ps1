# 运行测试（headless）。当前轮次的 JUnit 在 reports/test-*/report_1/results.xml。
# R3：首次资源导入前幂等写入 reports/.gdignore，隔离被忽略的报告目录。
# R2：运行结束写出 reports/test-*/test_manifest.json，把证据绑定到被测提交与 JUnit。
# R7：-Suite 指定局部套件（默认 res://tests 全量），清单中保留准确范围。
param(
    [string]$Godot = "godot",
    [string]$Suite = "res://tests"
)

# PowerShell 7.3+ 的原生命令错误由脚本按实际退出码处理。
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).ProviderPath
$runName = "test-$([DateTime]::UtcNow.ToString('yyyyMMddTHHmmss'))-$([Guid]::NewGuid().ToString('N'))"
$runRelative = "reports/$runName"
$runDir = Join-Path $projectRoot $runRelative
New-Item -ItemType Directory -Path $runDir -ErrorAction Stop | Out-Null
$diagnostics = Join-Path $runDir "diagnostics.log"
$junitPath = Join-Path $runDir "report_1/results.xml"
$manifestPath = Join-Path $runDir "test_manifest.json"

# R3：reports/ 下放的是运行证据，必须在首次资源导入前让 Godot 跳过整目录，
# 否则被忽略的旧报告里引用当前分支缺失的资源会污染导入日志（退出码仍为 0，容易误判）。
# 幂等：已存在就不改写；.gdignore 在 reports/ 内，本身也随 reports/ 被忽略，不提交。
$gdignore = Join-Path $projectRoot "reports/.gdignore"
if (-not (Test-Path -LiteralPath $gdignore -PathType Leaf)) {
    New-Item -ItemType File -Path $gdignore -Force | Out-Null
}
$artWorkDir = Join-Path $projectRoot "art_work"
if (Test-Path -LiteralPath $artWorkDir -PathType Container) {
    $artWorkGdignore = Join-Path $artWorkDir ".gdignore"
    if (-not (Test-Path -LiteralPath $artWorkGdignore -PathType Leaf)) {
        New-Item -ItemType File -Path $artWorkGdignore -Force | Out-Null
    }
}

# R2：机器可读清单。导入或测试失败时也尽量保留已有字段，便于诊断。
$manifest = [ordered]@{
    schema_version = 1
    commit_sha     = $null
    tree_sha       = $null
    worktree_clean = $false
    scope          = "full"
    godot_version  = $null
    junit_path     = "$runRelative/report_1/results.xml"
    junit_sha256   = $null
    junit_suites   = $null
    junit_tests    = $null
    junit_failures = $null
    junit_errors   = $null
    junit_skipped  = $null
    import_exit    = $null
    test_exit      = $null
    entry_exit     = $null
}
$script:godotVersion = $null

function Write-Diagnostic([string]$Message) {
    Write-Host $Message
    Add-Content -LiteralPath $diagnostics -Value $Message -Encoding UTF8 -ErrorAction Continue
}

function Get-GitValue([string[]]$Arguments) {
    # 失败（无 git、非仓库、ref 缺失）返回 $null，与「命令成功但输出为空」区分。
    try {
        $output = & git -C $projectRoot @Arguments 2>$null
        if ($global:LASTEXITCODE -ne 0) { return $null }
        return (($output | Out-String).Trim())
    } catch {
        return $null
    }
}

function Initialize-ManifestIdentity {
    $commit = Get-GitValue -Arguments @('rev-parse', 'HEAD')
    if ($commit -match '^[0-9a-f]{40}$') { $manifest.commit_sha = $commit }
    $tree = Get-GitValue -Arguments @('rev-parse', 'HEAD^{tree}')
    if ($tree -match '^[0-9a-f]{40}$') { $manifest.tree_sha = $tree }
    $status = Get-GitValue -Arguments @('status', '--porcelain')
    if ($null -ne $status) { $manifest.worktree_clean = ($status.Length -eq 0) }
}

function ConvertTo-SuiteResourcePath([string]$Requested) {
    # 同时接受 res://tests/... 与相对路径 tests/...，统一为 res:// 形式。
    $value = $Requested.Trim()
    if (-not $value) { throw "Suite 不能为空。" }
    if (-not $value.StartsWith('res://')) {
        $relative = $value.TrimStart([char[]]('./\')).Replace('\', '/')
        $value = 'res://' + $relative
    }
    if ($value.Length -gt 'res://'.Length) { $value = $value.TrimEnd('/') }
    return $value
}

function Get-RootCount($Root, [string]$Name) {
    # gdUnit4 的根元素可能省略 errors/skipped；缺省按 0 记录，保持清单字段是整数。
    $raw = $Root.GetAttribute($Name)
    if ([string]::IsNullOrEmpty($raw)) { return 0 }
    $value = 0
    if ([int]::TryParse($raw, [ref]$value)) { return $value }
    return 0
}

function Get-FileSha256Lower([string]$Path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        try {
            return (([System.BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLowerInvariant())
        } finally {
            $stream.Dispose()
        }
    } finally {
        $sha.Dispose()
    }
}

function Update-ManifestJunit {
    if (-not (Test-Path -LiteralPath $junitPath -PathType Leaf)) { return }
    $manifest.junit_sha256 = Get-FileSha256Lower $junitPath
    try {
        $settings = New-Object System.Xml.XmlReaderSettings
        $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $reader = [System.Xml.XmlReader]::Create($junitPath, $settings)
        $document = New-Object System.Xml.XmlDocument
        try {
            $document.Load($reader)
        } finally {
            $reader.Dispose()
        }
        $root = $document.SelectSingleNode("/testsuites | /testsuite")
        if ($null -eq $root) { return }
        if ($root.LocalName -eq 'testsuites') {
            $manifest.junit_suites = $document.SelectNodes("/testsuites/testsuite").Count
        } else {
            $manifest.junit_suites = 1
        }
        $manifest.junit_tests = Get-RootCount $root 'tests'
        $manifest.junit_failures = Get-RootCount $root 'failures'
        $manifest.junit_errors = Get-RootCount $root 'errors'
        $manifest.junit_skipped = Get-RootCount $root 'skipped'
    } catch {
        Write-Diagnostic "manifest_junit_parse_error=$($_.Exception.Message)"
    }
}

function Write-TestManifest {
    Update-ManifestJunit
    $json = ConvertTo-Json -InputObject $manifest -Depth 4
    $encoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    [System.IO.File]::WriteAllText($manifestPath, $json + "`n", $encoding)
    Write-Diagnostic "manifest=$manifestPath"
    Write-Diagnostic "manifest_scope=$($manifest.scope)"
    Write-Diagnostic "manifest_worktree_clean=$($manifest.worktree_clean)"
}

function Invoke-Godot([string]$Stage, [string[]]$Arguments, [ref]$ExitCode) {
    $command = ConvertTo-Json -InputObject (@($godotPath) + $Arguments) -Compress
    Write-Diagnostic "$Stage command=$command"

    # 原生命令写入全局 LASTEXITCODE。先清空，启动失败时不会读到上一条命令的退出码。
    $global:LASTEXITCODE = $null
    $ErrorActionPreference = 'Continue'
    try {
        if ($Stage -eq "version") {
            $version = (& $godotPath @Arguments | Out-String).Trim()
            if (-not $version) { $version = "unavailable" }
            $script:godotVersion = $version
            Write-Diagnostic "godot_version=$version"
        } else {
            & $godotPath @Arguments | Write-Output
        }
    } catch {
        Write-Diagnostic "$Stage launch_error=$($_.Exception.Message)"
    }
    $nativeExit = $global:LASTEXITCODE
    if ($null -eq $nativeExit) {
        Write-Diagnostic "$Stage native_exit=unavailable"
        $ExitCode.Value = 127
        return
    }
    Write-Diagnostic "$Stage native_exit=$nativeExit"
    $ExitCode.Value = $nativeExit
}

Write-Diagnostic "diagnostics=$diagnostics"
Write-Diagnostic "os=$([Environment]::OSVersion.VersionString)"
Write-Diagnostic "powershell=$($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))"
Write-Diagnostic "project_workdir=$projectRoot"
Write-Diagnostic "godot_requested=$Godot"
Write-Diagnostic "junit=$junitPath"
Initialize-ManifestIdentity

# R7：先规范化并校验套件；默认全量不额外要求 tests/ 存在（CI 干净检出同样适用）。
try {
    $suitePath = ConvertTo-SuiteResourcePath $Suite
} catch {
    Write-Diagnostic "suite=$Suite"
    $manifest.entry_exit = 1
    Write-Diagnostic "entry_exit=1 $($_.Exception.Message)"
    Write-TestManifest
    exit 1
}
$manifest.scope = if ($suitePath -eq 'res://tests') { 'full' } else { $suitePath }
Write-Diagnostic "suite=$suitePath"
Write-Diagnostic "suite_scope=$($manifest.scope)"
if ($suitePath -ne 'res://tests') {
    $suiteLocal = Join-Path $projectRoot $suitePath.Substring('res://'.Length)
    if (-not (Test-Path -LiteralPath $suiteLocal)) {
        Write-Diagnostic "suite_exists=false"
        $manifest.entry_exit = 1
        Write-Diagnostic "entry_exit=1 指定的测试套件不存在：$suitePath"
        Write-TestManifest
        exit 1
    }
    Write-Diagnostic "suite_exists=true"
}

$godotCommand = Get-Command -Name $Godot -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -eq $godotCommand) {
    Write-Diagnostic "godot_path=unavailable"
    Write-Diagnostic "godot_version=unavailable"
    $manifest.entry_exit = 127
    Write-Diagnostic "entry_exit=127 找不到 Godot 可执行文件。"
    Write-TestManifest
    exit 127
}
$godotPath = $godotCommand.Path
Write-Diagnostic "godot_path=$godotPath"

Push-Location -LiteralPath $projectRoot
$godotExit = 0
$importFailed = $false
try {
    # 全量运行先验证门禁自身，再扫描登记资产。点跑 Godot 套件保持原有行为。
    if ($suitePath -eq 'res://tests') {
        foreach ($pythonArgs in @(
            @('-B', '-m', 'unittest', 'scripts/tools/test_check_art_quality.py'),
            @('-B', '-m', 'unittest', 'scripts/tools/test_import_asf_clip.py'),
            @('-B', 'scripts/tools/check_art_quality.py')
        )) {
            Write-Diagnostic "python $($pythonArgs -join ' ')"
            $global:LASTEXITCODE = $null
            & python @pythonArgs | ForEach-Object { Write-Diagnostic "$_" }
            if ($global:LASTEXITCODE -ne 0) {
                $manifest.entry_exit = 1
                Write-Diagnostic "entry_exit=1 python_exit=$global:LASTEXITCODE"
                Write-TestManifest
                exit 1
            }
        }
    }
    Invoke-Godot "version" @("--version") ([ref]$godotExit)
    $manifest.godot_version = $script:godotVersion
    Invoke-Godot "import" @("--headless", "--path", $projectRoot, "--import") ([ref]$godotExit)
    $manifest.import_exit = $godotExit
    if ($godotExit -ne 0) {
        $importFailed = $true
    } else {
        Invoke-Godot "test" @(
            "--headless", "--path", $projectRoot, "-s", "addons/gdUnit4/bin/GdUnitCmdTool.gd",
            "-a", $suitePath, "--ignoreHeadlessMode", "-rd", "res://$runRelative"
        ) ([ref]$godotExit)
        $manifest.test_exit = $godotExit
    }
} finally {
    Pop-Location
}

if ($importFailed) {
    $manifest.entry_exit = $godotExit
    Write-Diagnostic "entry_exit=$godotExit 资源导入失败，跳过测试。"
    Write-TestManifest
    exit $godotExit
}

if ($godotExit -ne 0) {
    $manifest.entry_exit = $godotExit
    Write-Diagnostic "entry_exit=$godotExit 测试进程返回非零。"
    Write-TestManifest
    exit $godotExit
}

try {
    if (-not (Test-Path -LiteralPath $junitPath -PathType Leaf)) {
        throw "本轮未生成 JUnit 报告。"
    }

    $report = New-Object System.Xml.XmlDocument
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $reader = [System.Xml.XmlReader]::Create($junitPath, $settings)
    try {
        $report.Load($reader)
    } finally {
        $reader.Dispose()
    }

    $root = $report.SelectSingleNode("/testsuites | /testsuite")
    if ($null -eq $root) {
        throw "JUnit 根元素必须是 testsuites 或 testsuite。"
    }
    $testCount = 0
    if ($root.GetAttribute("tests") -notmatch '^[0-9]+$' -or
        -not [int]::TryParse($root.GetAttribute("tests"), [ref]$testCount) -or $testCount -le 0) {
        throw "JUnit tests 必须是正整数。"
    }
    if ($null -eq $report.SelectSingleNode("/testsuites/testsuite/testcase | /testsuite/testcase")) {
        throw "JUnit 缺少 testcase 元素。"
    }
} catch {
    $manifest.entry_exit = 1
    Write-Diagnostic "entry_exit=1 JUnit 校验失败。$($_.Exception.Message)"
    Write-TestManifest
    exit 1
}

$manifest.entry_exit = 0
Write-TestManifest
Write-Diagnostic "junit_tests=$($manifest.junit_tests)"
Write-Diagnostic "entry_exit=0"
exit 0
