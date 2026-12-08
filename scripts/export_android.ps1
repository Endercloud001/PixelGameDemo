# Export a signed Android debug APK using the configured Godot editor SDK and debug key.
param(
    [string]$Godot = "godot",
    [string]$AndroidSdk = $env:ANDROID_HOME,
    [string]$BaselinePath = '',
    [switch]$RequireClean
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$projectRoot = Split-Path -Parent $PSScriptRoot
$godotPath = (Get-Command -Name $Godot -CommandType Application | Select-Object -First 1).Path
$version = (& $godotPath --version | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or "$version" -notmatch '^4\.3\.stable(?:\.|$)') {
    throw "Android export requires Godot 4.3.stable. Found '$version'."
}

function Invoke-Godot([string]$Stage, [string[]]$Arguments) {
    & $godotPath --headless --path $projectRoot @Arguments | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "$Stage failed (Godot exit $LASTEXITCODE)."
    }
}

$outputDirectory = Join-Path $projectRoot 'build/android'
$null = New-Item -ItemType Directory -Force -Path $outputDirectory
$outputApk = Join-Path $outputDirectory 'PixelGameDemo-debug.apk'
$temporaryApk = Join-Path $outputDirectory "pending-$([Guid]::NewGuid().ToString('N')).apk"
$temporaryReport = "$temporaryApk.json"
$outputReport = "$outputApk.json"
# Godot and Gradle both modify the project's generated Android template.
$exportLock = [IO.File]::Open((Join-Path $outputDirectory '.export.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $buildSha = & git -C $projectRoot rev-parse --verify HEAD
    if ($LASTEXITCODE -ne 0 -or $buildSha -cnotmatch '^[0-9a-f]{40}$') {
        throw 'Could not resolve the Android build commit.'
    }
    $worktreeStatus = & git -C $projectRoot status --porcelain=v1 --untracked-files=all
    if ($LASTEXITCODE -ne 0 -or ($RequireClean -and $worktreeStatus)) {
        throw 'Android candidate export requires a clean Git worktree.'
    }
    $buildDirty = ([bool]$worktreeStatus).ToString().ToLowerInvariant()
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
    $previousBuildInfo = $env:PIXEL_GAME_BUILD_INFO
    $env:PIXEL_GAME_BUILD_INFO = "BUILD_SHA=$buildSha`nBUILD_DIRTY=$buildDirty`n"
    $env:GRADLE_OPTS = "$previousGradleOpts -Dorg.gradle.daemon=false".Trim()
    try {
        Invoke-Godot 'Android resource import' @('--import')
        Invoke-Godot 'Android export' $exportArgs
    } finally {
        $env:GRADLE_OPTS = $previousGradleOpts
        $env:PIXEL_GAME_BUILD_INFO = $previousBuildInfo
    }
    $currentSha = & git -C $projectRoot rev-parse --verify HEAD
    if ($LASTEXITCODE -ne 0 -or $currentSha -cne $buildSha) {
        throw 'Git HEAD changed during Android export.'
    }
    if ($RequireClean) {
        $currentStatus = & git -C $projectRoot status --porcelain=v1 --untracked-files=all
        if ($LASTEXITCODE -ne 0 -or $currentStatus) { throw 'Git worktree changed during Android export.' }
    }
    & (Join-Path $PSScriptRoot 'verify_android_apk.ps1') -Apk $temporaryApk -AndroidSdk $AndroidSdk `
        -BuildSha $buildSha -BaselinePath $BaselinePath -WriteBaselinePath $temporaryReport
    Move-Item -LiteralPath $temporaryApk -Destination $outputApk -Force
    Move-Item -LiteralPath $temporaryReport -Destination $outputReport -Force
    Write-Output "apk=$outputApk"
    Write-Output "apk_report=$outputReport"
} finally {
    if (Test-Path -LiteralPath $temporaryReport -PathType Leaf) {
        Remove-Item -LiteralPath $temporaryReport
    }
    if (Test-Path -LiteralPath $temporaryApk -PathType Leaf) {
        Remove-Item -LiteralPath $temporaryApk
    }
    $exportLock.Dispose()
}
