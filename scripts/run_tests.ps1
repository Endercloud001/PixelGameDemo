# 运行全部测试（headless）。当前轮次的 JUnit 在 reports/test-*/report_1/results.xml。
param(
    [string]$Godot = "godot"
)

# PowerShell 7.3+ 的原生命令错误由脚本按实际退出码处理。
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).ProviderPath
$runName = "test-$([DateTime]::UtcNow.ToString('yyyyMMddTHHmmss'))-$([Guid]::NewGuid().ToString('N'))"
$runRelative = "reports/$runName"
$runDir = Join-Path $projectRoot $runRelative
New-Item -ItemType Directory -Path $runDir -ErrorAction Stop | Out-Null
$diagnostics = Join-Path $runDir "diagnostics.log"

function Write-Diagnostic([string]$Message) {
    Write-Host $Message
    Add-Content -LiteralPath $diagnostics -Value $Message -Encoding UTF8 -ErrorAction Continue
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
$godotCommand = Get-Command -Name $Godot -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -eq $godotCommand) {
    Write-Diagnostic "godot_path=unavailable"
    Write-Diagnostic "godot_version=unavailable"
    Write-Diagnostic "entry_exit=127 找不到 Godot 可执行文件。"
    exit 127
}
$godotPath = $godotCommand.Path
Write-Diagnostic "godot_path=$godotPath"

$junitPath = Join-Path $runDir "report_1/results.xml"
Write-Diagnostic "junit=$junitPath"

Push-Location -LiteralPath $projectRoot
$godotExit = $null
try {
    Invoke-Godot "version" @("--version") ([ref]$godotExit)
    Invoke-Godot "import" @("--headless", "--path", $projectRoot, "--import") ([ref]$godotExit)
    if ($godotExit -ne 0) {
        Write-Diagnostic "entry_exit=$godotExit 资源导入失败，跳过测试。"
        exit $godotExit
    }
    Invoke-Godot "test" @(
        "--headless", "--path", $projectRoot, "-s", "addons/gdUnit4/bin/GdUnitCmdTool.gd",
        "-a", "res://tests", "--ignoreHeadlessMode", "-rd", "res://$runRelative"
    ) ([ref]$godotExit)
} finally {
    Pop-Location
}

if ($godotExit -ne 0) {
    Write-Diagnostic "entry_exit=$godotExit 测试进程返回非零。"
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
    Write-Diagnostic "entry_exit=1 JUnit 校验失败。$($_.Exception.Message)"
    exit 1
}

Write-Diagnostic "junit_tests=$testCount"
Write-Diagnostic "entry_exit=0"
exit 0
