# 导出 Windows 构建（headless），产物为 build/windows/PixelGameDemo.exe。
param(
    [string]$Godot = "godot"
)

# PowerShell 7.3+ 的原生命令错误由脚本按实际退出码处理。
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).ProviderPath
$runName = "export-$([DateTime]::UtcNow.ToString('yyyyMMddTHHmmss'))-$([Guid]::NewGuid().ToString('N'))"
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

$outputRelative = "build/windows/PixelGameDemo.exe"
$outputPath = Join-Path $projectRoot $outputRelative
Write-Diagnostic "artifact=$outputPath"

Push-Location -LiteralPath $projectRoot
$godotExit = $null
try {
    Invoke-Godot "version" @("--version") ([ref]$godotExit)
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $outputPath) -ErrorAction Stop | Out-Null
    Invoke-Godot "export" @(
        "--headless", "--path", ".", "--export-release", "Windows Desktop", $outputRelative
    ) ([ref]$godotExit)
} finally {
    Pop-Location
}

Write-Diagnostic "entry_exit=$godotExit"
exit $godotExit
