# Validate the packaged Android debug build with Android SDK Build-Tools 34.
# Reports the ADR-0009 size metrics (raw bytes, in-memory deflate ZIP reference,
# uncompressed entry total), the <= 55,000,000-byte content gate and optional
# baseline deltas / largest-entry growth attribution.
#
# Runtime resources and JSON tables come from data/runtime_manifest.json, the
# same manifest the Windows export smoke test consumes. -SkipToolChecks skips
# the Android SDK aapt/apksigner checks so a mock ZIP APK can be validated in a
# CI machine without an Android SDK.
param(
    [string]$Apk = (Join-Path $PSScriptRoot '../build/android/PixelGameDemo-debug.apk'),
    [string]$AndroidSdk = $env:ANDROID_HOME,
    [long]$MaxBytes = 55000000,
    [switch]$SkipToolChecks,
    [string]$BaselinePath = '',
    [string]$WriteBaselinePath = '',
    [string]$BuildSha = ''
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# 共享运行时清单：Windows 与 Android 校验的唯一真源，禁止在本脚本另存一份列表。
$manifestPath = Join-Path $PSScriptRoot '../data/runtime_manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "Runtime manifest not found: $manifestPath"
}
try {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -ErrorAction Stop
} catch {
    throw "Invalid runtime manifest '$manifestPath': $($_.Exception.Message)"
}
if ($manifest.version -ne 1) {
    throw "Unsupported runtime manifest version '$($manifest.version)': $manifestPath"
}
$requiredResources = @($manifest.required_resources)
$requiredDataJson = @($manifest.required_data_json)
if ($requiredResources.Count -eq 0 -or $requiredDataJson.Count -eq 0) {
    throw "Runtime manifest must list required_resources and required_data_json: $manifestPath"
}

# Resolve the Android SDK path: -AndroidSdk (defaults to ANDROID_HOME) ->
# ANDROID_SDK_ROOT -> Godot 4.3 editor settings. The editor settings fallback
# keeps a fresh checkout usable when no Android SDK environment variable is set.
$androidSdkPath = $null
$androidSdkSource = $null
if (-not $SkipToolChecks) {
    $androidSdkPath = $AndroidSdk
    $androidSdkSource = if ($PSBoundParameters.ContainsKey('AndroidSdk')) { '-AndroidSdk' } else { 'ANDROID_HOME' }
    if (-not $androidSdkPath) {
        $androidSdkPath = $env:ANDROID_SDK_ROOT
        $androidSdkSource = 'ANDROID_SDK_ROOT'
    }
    if (-not $androidSdkPath) {
        $godotSettings = Join-Path $env:APPDATA 'Godot/editor_settings-4.3.tres'
        if (Test-Path -LiteralPath $godotSettings -PathType Leaf) {
            $sdkMatch = [regex]::Match(
                (Get-Content -LiteralPath $godotSettings -Raw),
                '(?m)^\s*export/android/android_sdk_path\s*=\s*"([^"\r\n]*)"')
            if ($sdkMatch.Success -and $sdkMatch.Groups[1].Value) {
                $androidSdkPath = $sdkMatch.Groups[1].Value
                $androidSdkSource = $godotSettings
            }
        }
    }
    if (-not $androidSdkPath) {
        throw "Android SDK path is not configured. Pass -AndroidSdk, set ANDROID_HOME or ANDROID_SDK_ROOT, or set export/android/android_sdk_path in '$env:APPDATA\Godot\editor_settings-4.3.tres'."
    }
    if (-not (Test-Path -LiteralPath $androidSdkPath -PathType Container)) {
        throw "Android SDK directory does not exist: '$androidSdkPath' (from $androidSdkSource). Point that source or -AndroidSdk at an existing directory."
    }
}

$apkFile = Get-Item -LiteralPath $Apk
if ($apkFile.PSIsContainer -or $apkFile.Length -eq 0) {
    throw "Missing or empty APK: $Apk"
}
# Only the two shipped engine libraries per ABI are exempt.
$enginePaths = @(
    foreach ($abi in @('arm64-v8a', 'x86_64')) {
        "lib/$abi/libgodot_android.so"
        "lib/$abi/libc++_shared.so"
    }
)
$engineBytes = 0L
$seenEnginePaths = @{}

function ConvertTo-ApkAssetPath([string]$ResourcePath) {
    if ($ResourcePath -notmatch '^res://') {
        throw "Manifest path must start with res://: $ResourcePath"
    }
    return "assets/$($ResourcePath.Substring('res://'.Length))"
}

function Get-ApkEntry($Archive, [string]$Path) {
    $entry = $Archive.GetEntry($Path)
    if ($null -eq $entry -or $entry.Length -eq 0) {
        throw "Missing or empty APK entry: $Path"
    }
    return $entry
}

function Read-ApkEntryText($Entry) {
    $reader = [IO.StreamReader]::new($Entry.Open())
    try {
        return $reader.ReadToEnd()
    } finally {
        $reader.Dispose()
    }
}

# 场景/脚本/字体导出后会变成 .remap 或 .import 元数据，必须跟随到真实产物；
# 其余资源（如 .gdshader、JSON 数据表）直接核对条目本身。
function Resolve-ApkEntry($Archive, [string]$ResourcePath) {
    $assetPath = ConvertTo-ApkAssetPath $ResourcePath
    $entry = $Archive.GetEntry($assetPath)
    if ($null -ne $entry -and $entry.Length -gt 0) {
        return $entry
    }
    foreach ($suffix in @('.remap', '.import')) {
        $metadata = $Archive.GetEntry("$assetPath$suffix")
        if ($null -eq $metadata -or $metadata.Length -eq 0) {
            continue
        }
        $pathMatch = [regex]::Match((Read-ApkEntryText $metadata), '(?m)^path="res://([^"\r\n]+)"\r?$')
        if (-not $pathMatch.Success) {
            throw "Missing res:// path in APK entry: $($metadata.FullName)"
        }
        $targetPath = "assets/$($pathMatch.Groups[1].Value)"
        $target = $Archive.GetEntry($targetPath)
        if ($null -eq $target -or $target.Length -eq 0) {
            throw "APK entry points to a missing file: $($metadata.FullName) -> res://$($pathMatch.Groups[1].Value)"
        }
        return $target
    }
    throw "Missing or empty APK entry: $assetPath"
}

function Read-ApkTool([string]$Tool, [string[]]$Arguments) {
    $output = & $Tool @Arguments | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "APK check failed ($Tool exit $LASTEXITCODE). `n$output"
    }
    return $output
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

# Android SDK 工具检查：不带 -SkipToolChecks 时保持既有的完整 badging、ABI、
# 横屏与签名校验；mock APK 回归才跳过这一段。
$badging = $null
$launchActivity = $null
$signing = $null
if (-not $SkipToolChecks) {
    $buildTools = Join-Path (Resolve-Path -LiteralPath $androidSdkPath).ProviderPath 'build-tools/34.0.0'
    $aapt = Join-Path $buildTools 'aapt.exe'
    $apksigner = Join-Path $buildTools 'apksigner.bat'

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

    $manifestXml = Read-ApkTool $aapt @('dump', 'xmltree', $apkFile.FullName, 'AndroidManifest.xml')
    $activityName = [regex]::Match($badging, "(?m)^launchable-activity: name='([^']+)'").Groups[1].Value
    # aapt indents activity attributes by two spaces. Limit the check to that
    # activity's attributes so other activities cannot satisfy the assertion.
    $activityBlocks = [regex]::Matches($manifestXml, '(?m)^([ ]*)E: activity \([^\r\n]*\r?\n(?:\1  A: [^\r\n]*\r?\n)+')
    $launchActivity = $activityBlocks | Where-Object {
        $_.Value -match ('(?m)^ +A: android:name\([^\r\n]*\)="' + [regex]::Escape($activityName) + '"')
    }
    if (-not $activityName -or -not $launchActivity -or
        $launchActivity.Value -notmatch '(?m)^ +A: android:screenOrientation\([^\r\n]*\)=\(type 0x10\)0x0\s*$') {
        throw "Launcher activity is not locked to landscape. `n$manifestXml"
    }

    $signing = Read-ApkTool $apksigner @('verify', '--verbose', '--print-certs', $apkFile.FullName)
    if ($signing -notmatch '(?m)^Verified using v[23] scheme .*: true\s*$' -or
        $signing -notmatch '(?m)^Number of signers: 1\s*$') {
        throw "Expected a single signer and an APK v2 or v3 signature. `n$signing"
    }
}

$uncompressedEntriesBytes = [long]0
$entries = [System.Collections.Generic.List[object]]::new()
$mainScene = $null
$jsonVerified = 0
$resolvedBuildSha = 'unknown'
$buildDirty = 'unknown'
if ($BuildSha -and $BuildSha -cnotmatch '^[0-9a-f]{40}$') {
    throw '-BuildSha requires an expected full 40-hex commit SHA.'
}
$archive = [IO.Compression.ZipFile]::OpenRead($apkFile.FullName)
try {
    $buildInfoPath = 'assets/BUILD_INFO.txt'
    $buildInfoEntry = $archive.GetEntry($buildInfoPath)
    if ($null -ne $buildInfoEntry) {
        $buildInfo = Read-ApkEntryText $buildInfoEntry
        $shaLines = [regex]::Matches($buildInfo, '(?m)^BUILD_SHA=([^\r\n]*)\r?$')
        $dirtyLines = [regex]::Matches($buildInfo, '(?m)^BUILD_DIRTY=([^\r\n]*)\r?$')
        if ($shaLines.Count -ne 1 -or $shaLines[0].Groups[1].Value -cnotmatch '^[0-9a-f]{40}$' -or
            $dirtyLines.Count -ne 1 -or $dirtyLines[0].Groups[1].Value -cnotmatch '^(false|true)$') {
            throw "Invalid APK provenance in $buildInfoPath."
        }
        $resolvedBuildSha = $shaLines[0].Groups[1].Value
        $buildDirty = $dirtyLines[0].Groups[1].Value
    } elseif ($BuildSha) {
        throw "Missing APK provenance: $buildInfoPath"
    }
    if ($BuildSha -and $resolvedBuildSha -cne $BuildSha) {
        throw "APK build SHA mismatch: expected=$BuildSha embedded=$resolvedBuildSha"
    }
    # ADR-0009 install-size reference: the total uncompressed size of every APK
    # entry. The package uses extractNativeLibs=true, so this is much larger
    # than the raw artifact and is reported, not gated.
    foreach ($entry in $archive.Entries) {
        if ($enginePaths -ccontains $entry.FullName) {
            if ($seenEnginePaths.ContainsKey($entry.FullName) -or $entry.Length -eq 0) {
                throw "Duplicate or empty engine library: $($entry.FullName)"
            }
            $seenEnginePaths[$entry.FullName] = $true
            $engineBytes += [long]$entry.CompressedLength
        }
        $uncompressedEntriesBytes += [long]$entry.Length
        $entries.Add([pscustomobject]@{
            path = [string]$entry.FullName
            compressed_bytes = [long]$entry.CompressedLength
            uncompressed_bytes = [long]$entry.Length
        })
    }
    if ($seenEnginePaths.Count -ne $enginePaths.Count) {
        throw "Missing engine libraries: $($enginePaths.Where({ -not $seenEnginePaths.ContainsKey($_) }) -join ', ')"
    }
    $contentBytes = [long]$apkFile.Length - $engineBytes
    if ($contentBytes -le 0 -or $contentBytes -gt $MaxBytes) {
        throw "APK content exceeds ADR-0009 hard limit: content_bytes=$contentBytes max_content_bytes=$MaxBytes"
    }
    $mainScene = Read-MainScene (Get-ApkEntry $archive 'assets/project.binary')
    if ($mainScene -cnotmatch '^res://[^\r\n]+\.tscn$') {
        throw "Invalid application/run/main_scene: $mainScene"
    }
    # 清单资源 + 主场景：每一条都必须能在 APK assets/ 中解析到真实文件。
    foreach ($resource in @($mainScene) + $requiredResources) {
        $null = Resolve-ApkEntry $archive ([string]$resource)
    }
    # 每条必需 JSON 不仅核对条目存在，还实际读取内容并解析，防止空表或截断表。
    foreach ($resource in $requiredDataJson) {
        $jsonEntry = Resolve-ApkEntry $archive ([string]$resource)
        $jsonText = Read-ApkEntryText $jsonEntry
        if ([string]::IsNullOrWhiteSpace($jsonText)) {
            throw "Empty JSON in APK entry: $($jsonEntry.FullName)"
        }
        try {
            $parsedJson = ConvertFrom-Json -InputObject $jsonText -ErrorAction Stop
        } catch {
            throw "Invalid JSON in APK entry '$($jsonEntry.FullName)': $($_.Exception.Message)"
        }
        if ($null -eq $parsedJson) {
            throw "Invalid JSON in APK entry: $($jsonEntry.FullName)"
        }
        $jsonVerified++
    }
} finally {
    $archive.Dispose()
}

# ADR-0009 download reference: deflate the finished APK as one ZIP entry inside
# a MemoryStream with CompressionLevel.Optimal (no temporary file is written).
# This diagnostic does not measure store download size.

$deflateZipBytes = [long]0
$zipStream = [IO.MemoryStream]::new()
try {
    $zipArchive = [IO.Compression.ZipArchive]::new(
        $zipStream, [IO.Compression.ZipArchiveMode]::Create, $true)
    try {
        $zipEntry = $zipArchive.CreateEntry(
            'PixelGameDemo-debug.apk',
            [IO.Compression.CompressionLevel]::Optimal)
        $entryStream = $zipEntry.Open()
        $apkStream = [IO.File]::OpenRead($apkFile.FullName)
        try {
            $apkStream.CopyTo($entryStream)
        } finally {
            $apkStream.Dispose()
            $entryStream.Dispose()
        }
    } finally {
        $zipArchive.Dispose()
    }
    $deflateZipBytes = [long]$zipStream.Length
} finally {
    $zipStream.Dispose()
}

# Hash the APK through .NET so the check works in a PowerShell 5.1 session that
# has not auto-loaded Microsoft.PowerShell.Utility (where Get-FileHash is absent).
$sha256 = [Security.Cryptography.SHA256]::Create()
$apkStream = [IO.File]::OpenRead($apkFile.FullName)
try {
    $sha256Hex = -join ($sha256.ComputeHash($apkStream) |
        ForEach-Object { $_.ToString('x2') })
} finally {
    $apkStream.Dispose()
    $sha256.Dispose()
}
$sha256Hex = $sha256Hex.ToUpperInvariant()

# 可选基线：先读取上一份基线计算 SHA、三口径增量与增长最大的条目 Top-5，
# 再按需覆盖写入当前产物，让「没超限」也有归因，而不是只有一条硬门禁。
$baseline = $null
$baselineSha = $null
$deltaRaw = $null
$deltaDeflateZip = $null
$deltaUncompressed = $null
$growthEntries = @()
if (-not [string]::IsNullOrWhiteSpace($BaselinePath)) {
    if (-not (Test-Path -LiteralPath $BaselinePath -PathType Leaf)) {
        throw "Baseline file not found: $BaselinePath"
    }
    try {
        $baseline = Get-Content -LiteralPath $BaselinePath -Raw | ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw "Invalid baseline JSON '$BaselinePath': $($_.Exception.Message)"
    }
    foreach ($field in @('apk_sha256', 'raw_bytes', 'deflate_zip_bytes', 'uncompressed_entries_bytes', 'entries')) {
        if (-not ($baseline.PSObject.Properties.Name -contains $field)) {
            throw "Baseline is missing '$field': $BaselinePath"
        }
    }
    $previousUncompressed = @{}
    $previousCompressed = @{}
    foreach ($previous in @($baseline.entries)) {
        $previousPath = [string]$previous.path
        $previousUncompressed[$previousPath] = [long]$previous.uncompressed_bytes
        $previousCompressed[$previousPath] = [long]$previous.compressed_bytes
    }
    $baselineSha = [string]$baseline.apk_sha256
    if ($baselineSha -notmatch '^[0-9A-Fa-f]{64}$') {
        throw "Baseline apk_sha256 must be a 64-hex SHA-256 string (got '$baselineSha'): $BaselinePath"
    }
    $baselineSha = $baselineSha.ToUpperInvariant()
    $deltaRaw = [long]$apkFile.Length - [long]$baseline.raw_bytes
    $deltaDeflateZip = $deflateZipBytes - [long]$baseline.deflate_zip_bytes
    $deltaUncompressed = $uncompressedEntriesBytes - [long]$baseline.uncompressed_entries_bytes
    $growthEntries = @($entries | ForEach-Object {
        $oldUncompressed = if ($previousUncompressed.ContainsKey($_.path)) {
            $previousUncompressed[$_.path]
        } else {
            [long]0
        }
        $oldCompressed = if ($previousCompressed.ContainsKey($_.path)) {
            $previousCompressed[$_.path]
        } else {
            [long]0
        }
        [pscustomobject]@{
            path = $_.path
            delta_uncompressed_bytes = [long]$_.uncompressed_bytes - $oldUncompressed
            delta_compressed_bytes = [long]$_.compressed_bytes - $oldCompressed
        }
    } | Where-Object { $_.delta_compressed_bytes -gt 0 } |
        Sort-Object -Property @{ Expression = 'delta_compressed_bytes'; Descending = $true }, path |
        Select-Object -First 5)
}

if (-not [string]::IsNullOrWhiteSpace($WriteBaselinePath)) {
    $baselineDirectory = Split-Path -Parent $WriteBaselinePath
    if ($baselineDirectory -and -not (Test-Path -LiteralPath $baselineDirectory)) {
        New-Item -ItemType Directory -Force -Path $baselineDirectory | Out-Null
    }
    [ordered]@{
        build_sha = $resolvedBuildSha
        build_dirty = $buildDirty
        apk_sha256 = $sha256Hex
        json_verified = $jsonVerified
        raw_bytes = [long]$apkFile.Length
        deflate_zip_bytes = $deflateZipBytes
        uncompressed_entries_bytes = $uncompressedEntriesBytes
        engine_bytes = $engineBytes
        content_bytes = $contentBytes
        max_content_bytes = $MaxBytes
        headroom_bytes = $MaxBytes - $contentBytes
        entries = @($entries)
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $WriteBaselinePath -Encoding UTF8
}

if (-not $SkipToolChecks) {
    $badging -split '\r?\n' | Where-Object { $_ -match '^(package:|sdkVersion:|targetSdkVersion:|application-debuggable|native-code:)' }
    $launchActivity.Value -split '\r?\n' | Where-Object { $_ -match 'android:screenOrientation' }
    $signing.Trim()
}
Write-Output "main_scene=$mainScene"
Write-Output "manifest=$manifestPath"
Write-Output "required_resources=$($requiredResources.Count)"
Write-Output "required_data_json=$($requiredDataJson.Count)"
Write-Output "json_verified=$jsonVerified"
Write-Output "android_sdk=$(if ($SkipToolChecks) { 'skipped' } else { $androidSdkPath })"
Write-Output "android_tool_checks=$(if ($SkipToolChecks) { 'skipped' } else { 'pass' })"
Write-Output "bytes=$($apkFile.Length)"
Write-Output "raw_bytes=$($apkFile.Length)"
Write-Output "engine_bytes=$engineBytes"
Write-Output "content_bytes=$contentBytes"
Write-Output "max_content_bytes=$MaxBytes"
Write-Output "headroom_bytes=$($MaxBytes - $contentBytes)"

Write-Output "deflate_zip_bytes=$deflateZipBytes"
Write-Output "deflate_zip_note=AAB arm64 release download size is not measured by this script"
Write-Output "uncompressed_entries_bytes=$uncompressedEntriesBytes"
Write-Output "build_sha=$resolvedBuildSha"
Write-Output "build_dirty=$buildDirty"
Write-Output "sha256=$sha256Hex"
if ($null -ne $baseline) {
    Write-Output "baseline_sha256=$baselineSha"
    Write-Output "baseline_raw_bytes=$($baseline.raw_bytes)"
    Write-Output "delta_raw_bytes=$deltaRaw"
    Write-Output "delta_deflate_zip_bytes=$deltaDeflateZip"
    Write-Output "delta_uncompressed_bytes=$deltaUncompressed"
    Write-Output "growth_top=$($growthEntries.Count)"
    $growthIndex = 1
    foreach ($growth in $growthEntries) {
        Write-Output "growth_entry_$growthIndex=$($growth.path) delta_compressed_bytes=$($growth.delta_compressed_bytes) delta_uncompressed_bytes=$($growth.delta_uncompressed_bytes)"
        $growthIndex++
    }
}
if (-not [string]::IsNullOrWhiteSpace($WriteBaselinePath)) {
    Write-Output "baseline_written=$WriteBaselinePath"
}
