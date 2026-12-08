# CI 专用：从 Godot 官方发布页取得 4.3-stable 工具链，校验 SHA-512 后解压。
# 哈希取自 https://github.com/godotengine/godot-builds/releases/download/4.3-stable/SHA512-SUMS.txt
# 不依赖本机 PATH、缓存或预先存在的目录；Destination 必须不存在或为空。
# 用法：pwsh -File scripts/ci/install_godot.ps1 -Destination <新目录> [-WithTemplates]
# 成功后在 CI 中把 GODOT_BIN 写入 GITHUB_ENV，供后续步骤传给 -Godot。
param(
    [Parameter(Mandatory = $true)][string]$Destination,
    [switch]$WithTemplates,
    [switch]$WithAndroidTemplate
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$PSNativeCommandUseErrorActionPreference = $false

$base = 'https://github.com/godotengine/godot-builds/releases/download/4.3-stable'
$editorZip = 'Godot_v4.3-stable_win64.exe.zip'
$editorSha = 'ad09b7e19949327700dfbe64e35880a2a08091c0751277f5cc21b915e5df9b4fe93fb43c50d6bdfb9d16b46168592491aa698e0d2dbe9f92132e163dd77b97e1'
$templatesTpz = 'Godot_v4.3-stable_export_templates.tpz'
$templatesSha = '476366caf0fd45a8f24136cf9cf1dc0bc2b96f7c82d53e5f82200b55aefd07b286d283fd6f1ce29e0de70648c5a51d3b12f96c6d4fafd4e8c4878ecda6406d6a'

Add-Type -AssemblyName System.IO.Compression.FileSystem

if ((Test-Path -LiteralPath $Destination) -and
    (Get-ChildItem -LiteralPath $Destination -Force | Select-Object -First 1)) {
    throw "目标目录非空：$Destination"
}
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
$Destination = (Resolve-Path -LiteralPath $Destination).ProviderPath
$downloads = Join-Path $Destination 'downloads'
New-Item -ItemType Directory -Path $downloads | Out-Null

function Get-Verified([string]$Name, [string]$ExpectedSha) {
    $path = Join-Path $downloads $Name
    Invoke-WebRequest -Uri "$base/$Name" -OutFile $path -MaximumRetryCount 3 -RetryIntervalSec 5 -TimeoutSec 180
    $actual = (Get-FileHash -Algorithm SHA512 -LiteralPath $path).Hash.ToLowerInvariant()
    Write-Host "$Name sha512=$actual"
    if ($actual -ne $ExpectedSha) {
        Remove-Item -LiteralPath $path -Force
        throw "$Name 的 SHA-512 与官方清单不一致，期望 $ExpectedSha"
    }
    return $path
}

# 直接使用编辑器主程序。Godot 4.3 的 console wrapper 未给主程序路径加引号，含空格会启动失败。
$editorPath = Get-Verified $editorZip $editorSha
$godotDir = Join-Path $Destination 'godot'
[System.IO.Compression.ZipFile]::ExtractToDirectory($editorPath, $godotDir)
$godotExe = Join-Path $godotDir 'Godot_v4.3-stable_win64.exe'
if (-not (Test-Path -LiteralPath $godotExe -PathType Leaf)) {
    throw "解压后缺少 $godotExe"
}
# Godot 自包含模式从编辑器同目录的 editor_data 查找模板。
New-Item -ItemType File -Path (Join-Path $godotDir '_sc_') | Out-Null
$global:LASTEXITCODE = $null
$version = (& $godotExe --version | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $version -notmatch '^4\.3\.stable\.official\.[0-9a-f]+$') {
    throw "Godot 版本不符：exit=$LASTEXITCODE version='$version'"
}
Write-Host "godot_version=$version"

if ($WithTemplates -or $WithAndroidTemplate) {
    $templatesPath = Get-Verified $templatesTpz $templatesSha
    $tplTmp = Join-Path $Destination 'templates_extract'
    [System.IO.Compression.ZipFile]::ExtractToDirectory($templatesPath, $tplTmp)
    $tplSource = Join-Path $tplTmp 'templates'
    $tplVersion = (Get-Content -LiteralPath (Join-Path $tplSource 'version.txt') -Raw).Trim()
    if ($tplVersion -ne '4.3.stable') {
        throw "导出模板版本不符：'$tplVersion'"
    }
    $tplTarget = Join-Path $godotDir 'editor_data\export_templates\4.3.stable'
    New-Item -ItemType Directory -Path $tplTarget -Force | Out-Null
    $requestedTemplates = @('version.txt')
    if ($WithTemplates) { $requestedTemplates += 'windows_release_x86_64.exe' }
    if ($WithAndroidTemplate) { $requestedTemplates += 'android_source.zip' }
    foreach ($name in $requestedTemplates) {
        Copy-Item -LiteralPath (Join-Path $tplSource $name) -Destination $tplTarget
    }
    Write-Host "export_templates=$tplTarget version=$tplVersion"
}

if ($env:GITHUB_ENV) {
    Add-Content -LiteralPath $env:GITHUB_ENV -Value "GODOT_BIN=$godotExe" -Encoding utf8
}
Write-Host "GODOT_BIN=$godotExe"
exit 0
