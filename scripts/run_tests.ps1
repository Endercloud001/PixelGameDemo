# 运行全部测试（headless），并写出 JUnit XML。
# 首次在新检出的目录运行时，先做一次无窗口资源导入；导入失败则不执行测试。
# 报告位置：reports/report<NN>/results.xml
param(
    [string]$Godot = "godot"
)

# 显式设为 $false：不要让 PowerShell 7.3+ 把原生命令的非零退出码当成脚本异常，
# 退出码交给下面逐条检查并原样返回（测试失败退出 100 是正常结果，不是脚本错误）。
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = Resolve-Path (Join-Path $PSScriptRoot "..")

$godotCommand = Get-Command $Godot -ErrorAction SilentlyContinue
if ($null -eq $godotCommand) {
    Write-Host "无法启动 Godot：'$Godot' 不存在或不在 PATH 中，未执行测试。" -ForegroundColor Red
    exit 127
}

$LASTEXITCODE = $null
& $Godot --headless --path $projectRoot --import
$importExitCode = $LASTEXITCODE
if ($null -eq $importExitCode) {
    Write-Host "无法启动 Godot：'$Godot'，未执行测试。" -ForegroundColor Red
    exit 127
}
if ($importExitCode -ne 0) {
    Write-Host "资源导入失败（exit $importExitCode），未执行测试。" -ForegroundColor Red
    exit $importExitCode
}

$LASTEXITCODE = $null
& $Godot --headless --path $projectRoot -s addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests --ignoreHeadlessMode -rd res://reports
$testExitCode = $LASTEXITCODE
if ($null -eq $testExitCode) {
    Write-Host "无法启动 Godot：'$Godot'，测试未执行。" -ForegroundColor Red
    exit 127
}
exit $testExitCode
