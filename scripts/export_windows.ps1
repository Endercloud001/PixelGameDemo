# 导出 Windows 构建（headless），产物为 build/windows/PixelGameDemo.exe。
param(
    [string]$Godot = "godot",
    [string]$OutputRelative = "build/windows/PixelGameDemo.exe"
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

function Get-BuildSha {
    $git = Get-Command -Name git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $git) { return "unknown" }

    $gitRoot = & $git.Path rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $gitRoot) { return "unknown" }
    if ([IO.Path]::GetFullPath($gitRoot) -ne $projectRoot) { return "unknown" }

    $sha = & $git.Path rev-parse --verify HEAD 2>$null
    if ($LASTEXITCODE -ne 0 -or $sha -notmatch '^[a-f0-9]{40}$') { return "unknown" }
    $status = & $git.Path status --porcelain 2>$null
    if ($LASTEXITCODE -ne 0) { return "unknown" }
    if ($status) { return "$sha-dirty" }
    return $sha
}

function Invoke-Godot([string]$Stage, [string[]]$Arguments, [ref]$ExitCode) {
    $command = ConvertTo-Json -InputObject (@($godotPath) + $Arguments) -Compress
    Write-Diagnostic "$Stage command=$command"

    # 原生命令写入全局 LASTEXITCODE。先清空，启动失败时不会读到上一条命令的退出码。
    $global:LASTEXITCODE = $null
    $ErrorActionPreference = 'Continue'
    try {
        if ($Stage -eq "version") {
            $script:godotVersion = (& $godotPath @Arguments | Out-String).Trim()
            if (-not $script:godotVersion) { $script:godotVersion = "unknown" }
            Write-Diagnostic "godot_version=$script:godotVersion"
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

$outputPath = [IO.Path]::GetFullPath((Join-Path $projectRoot $OutputRelative))
$buildRoot = (Join-Path $projectRoot 'build') + [IO.Path]::DirectorySeparatorChar
if (-not $outputPath.StartsWith($buildRoot, [StringComparison]::OrdinalIgnoreCase) -or
    [IO.Path]::GetFileName($outputPath) -ne 'PixelGameDemo.exe') {
    Write-Diagnostic 'entry_exit=1 导出目标必须是项目 build/ 下的 PixelGameDemo.exe。'
    exit 1
}
$outputDirectory = Split-Path -Parent $outputPath
Write-Diagnostic "artifact=$outputPath"

Push-Location -LiteralPath $projectRoot
$godotExit = $null
$script:godotVersion = "unknown"
$previousBuildInfo = $env:PIXEL_GAME_BUILD_INFO
try {
    Invoke-Godot "version" @("--version") ([ref]$godotExit)
    $sha = Get-BuildSha
    $buildTime = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
    $buildInfo = "BUILD_SHA=$sha`nBUILD_TIME=$buildTime`nGODOT_VERSION=$script:godotVersion`nPLATFORM=windows-x86_64`n"
    $env:PIXEL_GAME_BUILD_INFO = $buildInfo
    Write-Diagnostic "build_sha=$sha"
    New-Item -ItemType Directory -Force -Path $outputDirectory -ErrorAction Stop | Out-Null
    Invoke-Godot "export" @(
        "--headless", "--path", ".", "--export-release", "Windows Desktop", $OutputRelative
    ) ([ref]$godotExit)
    if ($godotExit -eq 0) {
        if (-not (Test-Path -LiteralPath $outputPath -PathType Leaf)) {
            throw "找不到导出产物 $outputPath。"
        }
        . (Join-Path $PSScriptRoot 'measure_windows_content.ps1')
        $sizeMetrics = Measure-WindowsGameContent $outputPath
        foreach ($metric in $sizeMetrics.PSObject.Properties) {
            Write-Diagnostic "$($metric.Name)=$($metric.Value)"
        }
        $buildInfoPath = Join-Path $outputDirectory 'BUILD_INFO.txt'
        [IO.File]::WriteAllText($buildInfoPath, $buildInfo, [Text.UTF8Encoding]::new($false))
        Write-Diagnostic "build_info=$buildInfoPath"
    }
} catch {
    Write-Diagnostic "entry_exit=1 导出失败。$($_.Exception.Message)"
    exit 1
} finally {
    $env:PIXEL_GAME_BUILD_INFO = $previousBuildInfo
    Pop-Location
}

Write-Diagnostic "entry_exit=$godotExit"
exit $godotExit
