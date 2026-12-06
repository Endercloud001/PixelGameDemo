# Validate the packaged Android debug build with Android SDK Build-Tools 34.
param(
    [string]$Apk = (Join-Path $PSScriptRoot '../build/android/PixelGameDemo-debug.apk'),
    [string]$AndroidSdk = $env:ANDROID_HOME
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if (-not $AndroidSdk) { $AndroidSdk = $env:ANDROID_SDK_ROOT }
if (-not $AndroidSdk) { throw 'Set ANDROID_HOME or pass -AndroidSdk.' }
$apkFile = Get-Item -LiteralPath $Apk
if ($apkFile.PSIsContainer -or $apkFile.Length -eq 0) {
    throw "Missing or empty APK: $Apk"
}

$buildTools = Join-Path (Resolve-Path -LiteralPath $AndroidSdk).ProviderPath 'build-tools/34.0.0'
$aapt = Join-Path $buildTools 'aapt.exe'
$apksigner = Join-Path $buildTools 'apksigner.bat'

function Read-ApkTool([string]$Tool, [string[]]$Arguments) {
    $output = & $Tool @Arguments | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "APK check failed ($Tool exit $LASTEXITCODE). `n$output"
    }
    return $output
}

$badging = Read-ApkTool $aapt @('dump', 'badging', $apkFile.FullName)
if ($badging -cnotmatch "(?m)^package: name='org\.pixelgamedemo\.vs1' " -or
    $badging -notmatch "(?m)^sdkVersion:'26'\s*$" -or
    $badging -notmatch "(?m)^targetSdkVersion:'34'\s*$" -or
    $badging -notmatch '(?m)^application-debuggable\s*$') {
    throw "Unexpected package ID, SDK levels or debug flag. `n$badging"
}

$nativeCode = [regex]::Match($badging, '(?m)^native-code: (.*)$')
$abis = [regex]::Matches($nativeCode.Groups[1].Value, "'([^']+)'") |
    ForEach-Object { $_.Groups[1].Value } | Sort-Object
if (($abis -join ',') -cne 'arm64-v8a,x86_64') {
    throw "Unexpected native ABIs: $abis"
}

$manifest = Read-ApkTool $aapt @('dump', 'xmltree', $apkFile.FullName, 'AndroidManifest.xml')
$activityName = [regex]::Match($badging, "(?m)^launchable-activity: name='([^']+)'").Groups[1].Value
# aapt indents activity attributes by two spaces. Limit the check to that
# activity's attributes so other activities cannot satisfy the assertion.
$activityBlocks = [regex]::Matches($manifest, '(?m)^([ ]*)E: activity \([^\r\n]*\r?\n(?:\1  A: [^\r\n]*\r?\n)+')
$launchActivity = $activityBlocks | Where-Object {
    $_.Value -match ('(?m)^ +A: android:name\([^\r\n]*\)="' + [regex]::Escape($activityName) + '"')
}
if (-not $activityName -or -not $launchActivity -or
    $launchActivity.Value -notmatch '(?m)^ +A: android:screenOrientation\([^\r\n]*\)=\(type 0x10\)0x0\s*$') {
    throw "Launcher activity is not locked to landscape. `n$manifest"
}

$signing = Read-ApkTool $apksigner @('verify', '--verbose', '--print-certs', $apkFile.FullName)
if ($signing -notmatch '(?m)^Verified using v[23] scheme .*: true\s*$' -or
    $signing -notmatch '(?m)^Number of signers: 1\s*$') {
    throw "Expected a single signer and an APK v2 or v3 signature. `n$signing"
}

$badging -split '\r?\n' | Where-Object { $_ -match '^(package:|sdkVersion:|targetSdkVersion:|application-debuggable|native-code:)' }
$launchActivity.Value -split '\r?\n' | Where-Object { $_ -match 'android:screenOrientation' }
$signing.Trim()
Write-Output "bytes=$($apkFile.Length)"
Write-Output "sha256=$((Get-FileHash -LiteralPath $apkFile.FullName -Algorithm SHA256).Hash)"
