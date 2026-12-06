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

function Get-RequiredApkEntry($Archive, [string]$Path) {
    $entry = $Archive.GetEntry($Path)
    if ($null -eq $entry -or $entry.Length -eq 0) {
        throw "Missing or empty APK entry: $Path"
    }
    return $entry
}

function Read-MainScene($ProjectEntry) {
    # Godot 4.3 ECFG stores length-prefixed UTF-8 keys and Variant values.
    $stream = [IO.MemoryStream]::new()
    $reader = [IO.BinaryReader]::new($stream)
    $entryStream = $ProjectEntry.Open()
    try {
        $entryStream.CopyTo($stream)
        $stream.Position = 0
        $utf8 = [Text.Encoding]::UTF8
        if ($utf8.GetString($reader.ReadBytes(4)) -cne 'ECFG') {
            throw 'Invalid ECFG header in assets/project.binary.'
        }
        $count = $reader.ReadUInt32()
        for ($i = 0; $i -lt $count; $i++) {
            $keyLength = $reader.ReadUInt32()
            if ($keyLength -gt $stream.Length - $stream.Position) {
                throw 'Truncated setting key in assets/project.binary.'
            }
            $key = $utf8.GetString($reader.ReadBytes($keyLength))
            $valueLength = $reader.ReadUInt32()
            $valueEnd = $stream.Position + $valueLength
            if ($valueEnd -gt $stream.Length) {
                throw 'Truncated setting value in assets/project.binary.'
            }
            if ($key -ceq 'application/run/main_scene') {
                # The Godot Variant type ID for String is 4.
                if ($valueLength -lt 8 -or $reader.ReadUInt32() -ne 4) {
                    throw 'application/run/main_scene is not a Godot String.'
                }
                $pathLength = $reader.ReadUInt32()
                if ($pathLength -gt $valueEnd - $stream.Position) {
                    throw 'Truncated application/run/main_scene path.'
                }
                return $utf8.GetString($reader.ReadBytes($pathLength))
            }
            $stream.Position = $valueEnd
        }
        throw 'Missing application/run/main_scene in assets/project.binary.'
    } finally {
        $entryStream.Dispose()
        $reader.Dispose()
    }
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

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($apkFile.FullName)
try {
    $mainScene = Read-MainScene (Get-RequiredApkEntry $archive 'assets/project.binary')
    if ($mainScene -cnotmatch '^res://[^\r\n]+\.tscn$') {
        throw "Invalid application/run/main_scene: $mainScene"
    }
    $requiredResources = @(
        $mainScene.Substring('res://'.Length)
        'scenes/actors/player.tscn'
        'scripts/actors/player.gd'
        'scenes/ui/touch_controls.tscn'
        'scenes/ui/touch_control_layout.tres'
        'scenes/ui/touch_direction_layout.tres'
        'scenes/ui/touch_settings.tscn'
        'scripts/input/touch_controls.gd'
        'scripts/input/touch_control_layout.gd'
        'scripts/input/touch_settings.gd'
        'scripts/input/device_input_source.gd'
    )
    foreach ($resource in $requiredResources) {
        $remap = Get-RequiredApkEntry $archive "assets/$resource.remap"
        $reader = [IO.StreamReader]::new($remap.Open())
        try {
            $path = [regex]::Match($reader.ReadToEnd(), '(?m)^path="res://([^"\r\n]+)"\r?$')
        } finally {
            $reader.Dispose()
        }
        if (-not $path.Success) {
            throw "Missing res:// path in APK entry: $($remap.FullName)"
        }
        $null = Get-RequiredApkEntry $archive "assets/$($path.Groups[1].Value)"
    }
} finally {
    $archive.Dispose()
}

$badging -split '\r?\n' | Where-Object { $_ -match '^(package:|sdkVersion:|targetSdkVersion:|application-debuggable|native-code:)' }
$launchActivity.Value -split '\r?\n' | Where-Object { $_ -match 'android:screenOrientation' }
$signing.Trim()
Write-Output "main_scene=$mainScene"
Write-Output "bytes=$($apkFile.Length)"
Write-Output "sha256=$((Get-FileHash -LiteralPath $apkFile.FullName -Algorithm SHA256).Hash)"
