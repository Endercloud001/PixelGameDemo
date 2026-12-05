# 导出 Windows 构建（headless）：先创建输出目录，再调用 Godot，并原样传递退出码。
# 产物：build/windows/PixelGameDemo.exe
param(
    [string]$Godot = "godot"
)

$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$outputDir = Join-Path $projectRoot "build/windows"
$outputRelative = "build/windows/PixelGameDemo.exe"

$godotCommand = Get-Command $Godot -ErrorAction SilentlyContinue
if ($null -eq $godotCommand) {
    Write-Host "无法启动 Godot：'$Godot' 不存在或不在 PATH 中，未执行导出。" -ForegroundColor Red
    exit 127
}

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null

$LASTEXITCODE = $null
Push-Location -LiteralPath $projectRoot
try {
    & $Godot --headless --path . --export-release "Windows Desktop" $outputRelative
    $exportExitCode = $LASTEXITCODE
} finally {
    Pop-Location
}
if ($null -eq $exportExitCode) {
    Write-Host "无法启动 Godot：'$Godot'，未执行导出。" -ForegroundColor Red
    exit 127
}
exit $exportExitCode
