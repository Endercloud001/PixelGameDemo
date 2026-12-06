# Export a signed Android debug APK using the configured Godot editor SDK and debug key.
param(
    [string]$Godot = "godot",
    [string]$AndroidSdk = $env:ANDROID_HOME
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = Split-Path -Parent $PSScriptRoot
$godotPath = (Get-Command -Name $Godot -CommandType Application | Select-Object -First 1).Path
$version = & $godotPath --version
if ($LASTEXITCODE -ne 0 -or "$version" -notmatch '^4\.3\.stable(?:\.|$)') {
    throw "Android export requires Godot 4.3.stable. Found '$version'."
}

function Invoke-Godot([string]$Stage, [string[]]$Arguments) {
    & $godotPath --headless --path $projectRoot @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Stage failed (Godot exit $LASTEXITCODE)."
    }
}

$outputDirectory = Join-Path $projectRoot 'build/android'
$null = New-Item -ItemType Directory -Force -Path $outputDirectory
$outputApk = Join-Path $outputDirectory 'PixelGameDemo-debug.apk'
$temporaryApk = Join-Path $outputDirectory "pending-$([Guid]::NewGuid().ToString('N')).apk"
# Godot and Gradle both modify the project's generated Android template.
$exportLock = [IO.File]::Open((Join-Path $outputDirectory '.export.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $exportArgs = @('--export-debug', 'Android debug', $temporaryApk)
    $templateDirectory = Join-Path $projectRoot 'android'
    if (Test-Path -LiteralPath $templateDirectory) {
        $templateFiles = @(
            '.build_version'
            'build/build.gradle'
            'build/settings.gradle'
            'build/gradlew.bat'
            'build/gradle/wrapper/gradle-wrapper.jar'
            'build/gradle/wrapper/gradle-wrapper.properties'
        )
        $missing = @($templateFiles | Where-Object {
            -not (Test-Path -LiteralPath (Join-Path $templateDirectory $_) -PathType Leaf)
        })
        if ($missing.Count -gt 0) {
            throw "Incomplete Android template at '$templateDirectory'. Missing: $($missing -join ', '). Move the android directory aside to preserve its contents, then rerun this command."
        }
    } else {
        $exportArgs = @('--install-android-build-template') + $exportArgs
    }

    # A persistent Gradle daemon can keep the Godot Windows console wrapper open.
    $previousGradleOpts = $env:GRADLE_OPTS
    $env:GRADLE_OPTS = "$previousGradleOpts -Dorg.gradle.daemon=false".Trim()
    try {
        Invoke-Godot 'Android export' $exportArgs
    } finally {
        $env:GRADLE_OPTS = $previousGradleOpts
    }
    & (Join-Path $PSScriptRoot 'verify_android_apk.ps1') -Apk $temporaryApk -AndroidSdk $AndroidSdk
    Move-Item -LiteralPath $temporaryApk -Destination $outputApk -Force
    Write-Output "apk=$outputApk"
} finally {
    if (Test-Path -LiteralPath $temporaryApk -PathType Leaf) {
        Remove-Item -LiteralPath $temporaryApk
    }
    $exportLock.Dispose()
}
