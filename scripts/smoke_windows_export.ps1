# P0 Windows 导出玩法烟测（本地、隔离）：
#   1. 用 "Windows Desktop" 预设把当前工作树导出到 build/p0-windows-smoke/<run-id>/export/；
#   2. 只在该导出目录里启动 EXE，确认没有源码目录可回退，玩法来自内嵌 PCK；
#   3. 复用 res://scenes/demo/attack_hit_demo.tscn，断言玩家横向移动、近战真实命中、
#      必需运行时资源在包内且 tests/、reports/ 等开发路径未打包；
#   4. 原始 stdout/stderr、导出日志、汇总都写到同目录 evidence/。
#
# 退出码：0 全部通过；1 产物/执行/证据/断言失败；127 找不到 Godot。
# 本脚本不改 scripts/run_tests.ps1、scripts/export_windows.ps1，也不写 build/windows/。
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File scripts/smoke_windows_export.ps1 -Godot <godot.exe>
#   pwsh -File scripts/smoke_windows_export.ps1 -Godot <godot.exe> -RunId my-run
param(
    [string]$Godot = "godot",
    [string]$RunId = "",
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $false

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($RunId)) {
    $RunId = "$([DateTime]::UtcNow.ToString('yyyyMMddTHHmmss'))-$([Guid]::NewGuid().ToString('N'))"
}
# 目录名不带空格/特殊字符，避免命令行参数被拆开。
$RunId = $RunId -replace '[^A-Za-z0-9._-]', '-'
if ([string]::IsNullOrWhiteSpace($RunId)) {
    $RunId = "run"
}
$runRoot = Join-Path (Join-Path $projectRoot "build\p0-windows-smoke") $RunId
$exportDir = Join-Path $runRoot "export"
$evidenceDir = Join-Path $runRoot "evidence"
$exportLog = Join-Path $evidenceDir "export.log"
$exportErrLog = Join-Path $evidenceDir "export.stderr.log"
$summaryPath = Join-Path $evidenceDir "summary.txt"
$exePath = Join-Path $exportDir "PixelGameDemo.exe"
$buildInfoPath = Join-Path $exportDir "BUILD_INFO.txt"
$exportRelative = "build/p0-windows-smoke/$RunId/export/PixelGameDemo.exe"

$script:lastStdout = ""
$script:lastStderr = ""
$script:lastExportDiagPath = ""

function Get-Sha256Hex([string]$Path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        try {
            return ([System.BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '')
        } finally {
            $stream.Dispose()
        }
    } finally {
        $sha.Dispose()
    }
}

function Fail([string]$message) {
    Write-Host ""
    Write-Host "SMOKE RUN FAIL: $message" -ForegroundColor Red
    Write-Host "  evidence dir: $evidenceDir"
    if (Test-Path -LiteralPath $exportLog) {
        Write-Host "  --- export.log tail ---"
        Get-Content -LiteralPath $exportLog -Tail 15
    }
    if (Test-Path -LiteralPath $exportErrLog) {
        $exportErrText = Get-Content -LiteralPath $exportErrLog -Raw
        if (-not [string]::IsNullOrWhiteSpace($exportErrText)) {
            Write-Host "  --- export.stderr.log tail ---"
            Get-Content -LiteralPath $exportErrLog -Tail 15
        }
    }
    if ($script:lastStdout -and (Test-Path -LiteralPath $script:lastStdout)) {
        Write-Host "  --- last stdout tail ---"
        Get-Content -LiteralPath $script:lastStdout -Tail 25
    }
    if ($script:lastStderr -and (Test-Path -LiteralPath $script:lastStderr)) {
        $errText = Get-Content -LiteralPath $script:lastStderr -Raw
        if (-not [string]::IsNullOrWhiteSpace($errText)) {
            Write-Host "  --- last stderr tail ---"
            Get-Content -LiteralPath $script:lastStderr -Tail 25
        }
    }
    exit 1
}

# 只使用本项目 build/p0-windows-smoke/ 下的新目录，保留此前的烟测证据。
$runRootFull = [System.IO.Path]::GetFullPath($runRoot).TrimEnd('\')
$allowedRoot = [System.IO.Path]::GetFullPath(
    (Join-Path $projectRoot "build\p0-windows-smoke")
).TrimEnd('\')
if (-not $runRootFull.StartsWith($allowedRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Host "拒绝写入非烟测目录：$runRootFull" -ForegroundColor Red
    exit 1
}
New-Item -ItemType Directory -Force -Path $allowedRoot | Out-Null
try {
    New-Item -ItemType Directory -Path $runRootFull -ErrorAction Stop | Out-Null
} catch {
    Write-Host "无法创建新的烟测目录 '$runRootFull'。请使用未占用的 RunId。$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
New-Item -ItemType Directory -Path $exportDir, $evidenceDir | Out-Null

# 定位 Godot：-Godot 参数 > GODOT 环境变量 > PATH。
$godotSource = $null
$godotCommand = Get-Command $Godot -ErrorAction SilentlyContinue
if ($null -ne $godotCommand) {
    $godotSource = $godotCommand.Source
} elseif ($Godot -eq "godot" -and $env:GODOT -and (Test-Path -LiteralPath $env:GODOT)) {
    $godotSource = (Resolve-Path -LiteralPath $env:GODOT).Path
} elseif (Test-Path -LiteralPath $Godot) {
    $godotSource = (Resolve-Path -LiteralPath $Godot).Path
}
if ([string]::IsNullOrWhiteSpace($godotSource)) {
    Write-Host "无法启动 Godot：'$Godot' 不存在或不在 PATH 中，未执行烟测。" -ForegroundColor Red
    exit 127
}

# 统一用 .NET Process 启动：不经过 PowerShell 的原生命令错误流，
# 因此在 Windows PowerShell 5.1 和 pwsh 7 上都能稳定拿到退出码与完整输出。
# .NET 的 Arguments 是单个字符串，带空格的参数（如预设名）必须自己加引号。
function Quote-ProcessArgument([string]$value) {
    if ($value -match '[\s"]') {
        return '"' + ($value -replace '"', '\"') + '"'
    }
    return $value
}

function Invoke-DotNetProcess(
    [string]$fileName,
    [string[]]$arguments,
    [string]$workingDirectory,
    [string]$stdoutPath,
    [string]$stderrPath,
    [int]$timeoutSeconds,
    [string]$appDataPath = ""
) {
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $fileName
    $startInfo.Arguments = (($arguments | ForEach-Object { Quote-ProcessArgument $_ }) -join " ")
    $startInfo.WorkingDirectory = $workingDirectory
    $startInfo.UseShellExecute = $false
    if ($appDataPath) {
        $startInfo.EnvironmentVariables["APPDATA"] = $appDataPath
    }
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true
    try {
        $startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $startInfo.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    } catch {
        # 老 .NET 没有这两个属性时退回系统默认编码。
    }

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    if (-not $process.Start()) {
        throw "无法启动进程：$fileName"
    }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $timedOut = -not $process.WaitForExit($timeoutSeconds * 1000)
    if ($timedOut) {
        try { $process.Kill() } catch { }
        $process.WaitForExit()
    }

    $stdout = ""
    $stderr = ""
    try { $stdout = $stdoutTask.Result } catch { $stdout = "" }
    try { $stderr = $stderrTask.Result } catch { $stderr = "" }
    $exitCode = -1
    if (-not $timedOut) {
        $exitCode = $process.ExitCode
    }
    $process.Dispose()

    Set-Content -LiteralPath $stdoutPath -Value $stdout -Encoding UTF8
    Set-Content -LiteralPath $stderrPath -Value $stderr -Encoding UTF8
    $script:lastStdout = $stdoutPath
    $script:lastStderr = $stderrPath
    return [pscustomobject]@{
        ExitCode = $exitCode
        TimedOut = $timedOut
        StdOut = $stdout
        StdErr = $stderr
        StdOutPath = $stdoutPath
        StdErrPath = $stderrPath
    }
}

# 导出失败时的取证。只在导出尝试返回非零退出码或超时时调用：
# 采集编辑器缓存（重点 packtmp*）、导出目录残留、环境变量与盘符余量、godot* 进程快照。
# 全程 try/catch，采集失败只记录，不抛出、不改写原始导出退出码与 stderr。
function Write-ExportFailureDiagnostics(
    [int]$Attempt,
    [int]$ExitCode,
    [bool]$TimedOut,
    [string]$OutputPath
) {
    # 先写内存再一次性落盘；任何一步失败只追加一行错误说明，绝不中断烟测。
    $lines = New-Object System.Collections.Generic.List[string]
    try {
        $now = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
        $lines.Add("P0 Windows export failure diagnostics")
        $lines.Add("captured_utc=$now")
        $lines.Add("attempt=$Attempt export_exit=$ExitCode timed_out=$TimedOut")
        $lines.Add("run_id=$RunId")
        $lines.Add("project_root=$projectRoot")
        $lines.Add("godot=$godotSource")
        $lines.Add("")

        # (b) Godot 编辑器缓存：自包含模式的 editor_data\cache 与 %APPDATA%\Godot。
        $cacheDirs = @()
        try {
            $editorCache = Join-Path (Split-Path -Parent $godotSource) "editor_data\cache"
            $cacheDirs += @{ Name = "godot_editor_data_cache"; Path = $editorCache }
        } catch {
            $lines.Add("cache_editor_data_path=unavailable error=$($_.Exception.Message)")
        }
        if (-not [string]::IsNullOrWhiteSpace($env:APPDATA)) {
            $cacheDirs += @{ Name = "appdata_godot"; Path = (Join-Path $env:APPDATA "Godot") }
        }
        if ($cacheDirs.Count -eq 0) {
            $lines.Add("[cache] no_candidate_paths")
        }
        foreach ($cache in $cacheDirs) {
            $cachePath = [string]$cache.Path
            $lines.Add("[cache] name=$($cache.Name) path=$cachePath")
            try {
                $exists = Test-Path -LiteralPath $cachePath -PathType Container
                $lines.Add("[cache] exists=$exists")
                if ($exists) {
                    $entries = @(Get-ChildItem -LiteralPath $cachePath -Force -ErrorAction Stop | Select-Object -First 50)
                    $lines.Add("[cache] top_level_entries=$($entries.Count) listed_at_most=50")
                    foreach ($entry in $entries) {
                        $kind = "file"
                        if ($entry.PSIsContainer) { $kind = "dir" }
                        $bytes = "na"
                        $mtime = "na"
                        try { if (-not $entry.PSIsContainer) { $bytes = $entry.Length } } catch { }
                        try { $mtime = $entry.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') } catch { }
                        $lines.Add("[cache] entry kind=$kind name=$($entry.Name) bytes=$bytes last_write_utc=$mtime")
                    }
                    $packTmps = @(Get-ChildItem -LiteralPath $cachePath -Filter "packtmp*" -Recurse -Force -ErrorAction Stop | Select-Object -First 20)
                    $lines.Add("[cache] packtmp_matches=$($packTmps.Count)")
                    foreach ($entry in $packTmps) {
                        $bytes = "na"
                        $mtime = "na"
                        try { if (-not $entry.PSIsContainer) { $bytes = $entry.Length } } catch { }
                        try { $mtime = $entry.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') } catch { }
                        $lines.Add("[cache] packtmp path=$($entry.FullName) bytes=$bytes last_write_utc=$mtime")
                    }
                    # 可写性探测：创建后立即删除，失败只记录。
                    $probePath = Join-Path $cachePath (".smoke-write-probe-" + [Guid]::NewGuid().ToString('N') + ".tmp")
                    try {
                        Set-Content -LiteralPath $probePath -Value "probe" -Encoding ASCII -ErrorAction Stop
                        if (-not (Test-Path -LiteralPath $probePath)) { throw "探测文件创建后不可见" }
                        Remove-Item -LiteralPath $probePath -Force -ErrorAction Stop
                        $lines.Add("[cache] write_probe=ok")
                    } catch {
                        $lines.Add("[cache] write_probe=failed error=$($_.Exception.Message)")
                        try { if (Test-Path -LiteralPath $probePath) { Remove-Item -LiteralPath $probePath -Force -ErrorAction SilentlyContinue } } catch { }
                    }
                }
            } catch {
                $lines.Add("[cache] inspection_failed error=$($_.Exception.Message)")
            }
        }

        # (c) 导出目录里本次失败遗留的文件。
        $lines.Add("")
        $lines.Add("[export_dir] path=$exportDir")
        try {
            if (Test-Path -LiteralPath $exportDir -PathType Container) {
                $residual = @(Get-ChildItem -LiteralPath $exportDir -Force -ErrorAction Stop | Select-Object -First 50)
                $lines.Add("[export_dir] entries=$($residual.Count) listed_at_most=50")
                foreach ($entry in $residual) {
                    $kind = "file"
                    if ($entry.PSIsContainer) { $kind = "dir" }
                    $bytes = "na"
                    $mtime = "na"
                    try { if (-not $entry.PSIsContainer) { $bytes = $entry.Length } } catch { }
                    try { $mtime = $entry.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') } catch { }
                    $lines.Add("[export_dir] entry kind=$kind name=$($entry.Name) bytes=$bytes last_write_utc=$mtime")
                }
            } else {
                $lines.Add("[export_dir] exists=false")
            }
        } catch {
            $lines.Add("[export_dir] inspection_failed error=$($_.Exception.Message)")
        }

        # (d) 关键环境变量与所在盘符剩余空间。
        $lines.Add("")
        $lines.Add("[env]")
        $driveRoots = @()
        foreach ($envName in @("APPDATA", "LOCALAPPDATA", "TEMP", "RUNNER_TEMP")) {
            $envValue = [Environment]::GetEnvironmentVariable($envName)
            if ([string]::IsNullOrWhiteSpace($envValue)) {
                $lines.Add("env name=$envName value=<unset>")
                continue
            }
            $lines.Add("env name=$envName value=$envValue")
            try {
                $envRoot = [System.IO.Path]::GetPathRoot($envValue)
                if (-not [string]::IsNullOrWhiteSpace($envRoot) -and ($driveRoots -notcontains $envRoot)) {
                    $driveRoots += $envRoot
                }
            } catch { }
        }
        try {
            $projectDriveRoot = [System.IO.Path]::GetPathRoot($projectRoot)
            if (-not [string]::IsNullOrWhiteSpace($projectDriveRoot) -and ($driveRoots -notcontains $projectDriveRoot)) {
                $driveRoots += $projectDriveRoot
            }
        } catch { }
        $lines.Add("[disk]")
        foreach ($driveRoot in $driveRoots) {
            try {
                $drive = New-Object -TypeName System.IO.DriveInfo -ArgumentList $driveRoot
                $lines.Add("drive root=$driveRoot free_bytes=$($drive.AvailableFreeSpace) total_bytes=$($drive.TotalSize)")
            } catch {
                $lines.Add("drive root=$driveRoot free_bytes=unavailable error=$($_.Exception.Message)")
            }
        }

        # (e) 当前 godot* 进程快照与文件占用查询的可用性说明。
        $lines.Add("")
        $lines.Add("[processes]")
        $godotProcesses = @()
        try {
            $godotProcesses = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like "godot*" })
        } catch {
            $lines.Add("process_query_failed error=$($_.Exception.Message)")
        }
        $lines.Add("godot_process_count=$($godotProcesses.Count)")
        foreach ($godotProcess in $godotProcesses) {
            $startUtc = "unavailable"
            $imagePath = "unavailable"
            try { $startUtc = $godotProcess.StartTime.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') } catch { }
            try { $imagePath = $godotProcess.Path } catch { }
            $lines.Add("proc pid=$($godotProcess.Id) name=$($godotProcess.ProcessName) start_utc=$startUtc path=$imagePath")
        }
        $handleCommand = $null
        try {
            $handleCommand = Get-Command handle.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        } catch { }
        if ($null -eq $handleCommand) {
            $lines.Add("file_lock_owner=unavailable reason=handle_tool_missing")
        } else {
            $lines.Add("file_lock_owner=unavailable reason=query_not_attempted handle_tool=$($handleCommand.Source)")
        }
        $lines.Add("lock_owner_note=查询 packtmp 的具体持有句柄需要 handle.exe/openfiles 与足够权限；本诊断只读采集，不改动 Defender 设置，也不阻塞导出流程。")
    } catch {
        $lines.Add("diagnostics_error=$($_.Exception.Message)")
    }

    try {
        Set-Content -LiteralPath $OutputPath -Value $lines -Encoding UTF8 -ErrorAction Stop
        $script:lastExportDiagPath = $OutputPath
        Write-Host "导出失败诊断已写入：$OutputPath" -ForegroundColor Yellow
    } catch {
        Write-Host "无法写入导出失败诊断 '$OutputPath'：$($_.Exception.Message)" -ForegroundColor Yellow
        foreach ($line in $lines) { Write-Host "  diag: $line" }
    }
}

$versionRun = Invoke-DotNetProcess $godotSource @("--version") $projectRoot `
    (Join-Path $evidenceDir "version.stdout.log") (Join-Path $evidenceDir "version.stderr.log") 30
$godotVersion = ""
if (-not $versionRun.TimedOut) {
    $godotVersion = $versionRun.StdOut.Trim()
}

$commandsLog = Join-Path $evidenceDir "commands.txt"
$smokeSaveRoot = Join-Path $runRoot "run-saves"
$shellName = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'powershell.exe' } else { 'pwsh.exe' }
$shellPath = Join-Path $PSHOME $shellName
@(
    "project_root=$projectRoot",
    "godot=$godotSource",
    "godot_version=$godotVersion",
    "export: '$shellPath' -NoProfile -ExecutionPolicy Bypass -File scripts/export_windows.ps1 -Godot '$godotSource' -OutputRelative '$exportRelative' (cwd=$projectRoot)",
    "normal: '$exePath' --headless --quit-after 60 (cwd=$exportDir)",
    "smoke:  '$exePath' --headless --fixed-fps 60 res://scenes/demo/attack_hit_demo.tscn (cwd=$exportDir)",
    "run_smoke: '$exePath' --headless --fixed-fps 60 res://scenes/demo/run_flow_smoke.tscn -- '$smokeSaveRoot' (cwd=$exportDir)"
) | Set-Content -LiteralPath $commandsLog -Encoding UTF8

# 1) 隔离导出。相对输出路径统一用 /，避免 Godot 在含空格路径下把 \ 当成转义。
# CI 机器偶发 "Safe save failed ... packtmp"（PCK 临时文件写入失败）。原「短暂文件锁、退避可跨过」
# 的前提已被失败运行 48352716252 与 48378898377 反驳：这里不增加重试次数、不延长 Start-Sleep、
# 不改 Windows Defender 配置，只在失败时追加取证（export.attemptN.diag.txt），先拿数据再定修复。
$maxExportAttempts = 3
$exportFailureMessage = ""
$exportExit = 1
for ($attempt = 1; $attempt -le $maxExportAttempts; $attempt++) {
    # 清理前一次失败导出可能遗留的 Pix*.tmp 等临时文件，防止重跑成功后被当作多余文件拦截。
    if (Test-Path -LiteralPath $exportDir) {
        Get-ChildItem -LiteralPath $exportDir -Force | Remove-Item -Recurse -Force
    }
    try {
        $exportRun = Invoke-DotNetProcess $shellPath @(
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "scripts/export_windows.ps1",
            "-Godot", $godotSource, "-OutputRelative", $exportRelative
        ) $projectRoot $exportLog $exportErrLog 600
    } catch {
        Fail "无法启动 Godot 导出：$_"
    }
    if ($exportRun.TimedOut) {
        $exportFailureMessage = "Godot 导出超时（> 600 秒）"
        $exportExit = 1
        Write-ExportFailureDiagnostics $attempt $exportExit $true (Join-Path $evidenceDir "export.attempt$attempt.diag.txt") | Out-Null
        break
    }
    $exportExit = $exportRun.ExitCode
    Add-Content -LiteralPath $commandsLog -Value "export_attempt=$attempt export_exit=$exportExit" -Encoding UTF8
    if ($exportExit -eq 0) {
        break
    }
    # 仅非零退出时取证；诊断自身失败只记录，不改写原始退出码与 stderr。
    Write-ExportFailureDiagnostics $attempt $exportExit $false (Join-Path $evidenceDir "export.attempt$attempt.diag.txt") | Out-Null
    if ($attempt -lt $maxExportAttempts) {
        Write-Host "导出失败（exit $exportExit），第 $attempt/$maxExportAttempts 次，重试……" -ForegroundColor Yellow
        Copy-Item -LiteralPath $exportLog -Destination (Join-Path $evidenceDir "export.attempt$attempt.log") -ErrorAction SilentlyContinue
        Copy-Item -LiteralPath $exportErrLog -Destination (Join-Path $evidenceDir "export.attempt$attempt.stderr.log") -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    }
}
Add-Content -LiteralPath $commandsLog -Value "export_exit=$exportExit" -Encoding UTF8
if ($exportExit -ne 0) {
    # 最终失败时把最后一次诊断同步为固定名，方便 CI Artifact 与失败运行直接定位。
    if (-not [string]::IsNullOrWhiteSpace($script:lastExportDiagPath) -and
        (Test-Path -LiteralPath $script:lastExportDiagPath)) {
        try {
            Copy-Item -LiteralPath $script:lastExportDiagPath -Destination (Join-Path $evidenceDir "export.diag.txt") -Force -ErrorAction Stop
        } catch {
            Write-Host "无法同步 export.diag.txt：$($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($exportFailureMessage)) {
        Fail $exportFailureMessage
    }
    Fail "Godot 导出失败（exit $exportExit，已尝试 $maxExportAttempts 次）"
}

# 2) 产物检查：EXE 和标识齐全，导出目录无源码树或独立 PCK。
if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    Fail "缺少导出产物：$exePath"
}
$exeItem = Get-Item -LiteralPath $exePath
if ($exeItem.Length -lt 1MB) {
    Fail "导出产物过小：$($exeItem.Length) 字节"
}
. (Join-Path $PSScriptRoot 'measure_windows_content.ps1')
try {
    $sizeMetrics = Measure-WindowsGameContent $exePath
} catch {
    Fail $_.Exception.Message
}
if (-not (Test-Path -LiteralPath $buildInfoPath -PathType Leaf)) {
    Fail "缺少 BUILD_INFO.txt"
}
$foreign = @(Get-ChildItem -LiteralPath $exportDir -Force | Where-Object {
    $_.Name -notin @("PixelGameDemo.exe", "BUILD_INFO.txt")
})
if ($foreign.Count -gt 0) {
    Fail ("导出目录含多余文件：" + (($foreign | ForEach-Object { $_.Name }) -join ", "))
}

$presetText = Get-Content -LiteralPath (Join-Path $projectRoot "export_presets.cfg") -Raw
if ($presetText -notmatch '(?m)^binary_format/embed_pck=true\s*$') {
    Fail "Windows Desktop 预设未启用内嵌 PCK（binary_format/embed_pck）"
}
if ($presetText -notmatch 'tests/\*' -or $presetText -notmatch 'reports/\*') {
    Fail "Windows Desktop 预设未排除 tests/ 或 reports/"
}

# 3) 在导出目录里启动，防止从 cwd 误读源码 project.godot。
$smokeAppData = Join-Path $runRoot "user-data"
New-Item -ItemType Directory -Force -Path $smokeAppData | Out-Null
$normal = Invoke-DotNetProcess $exePath @("--headless", "--quit-after", "60") $exportDir `
    (Join-Path $evidenceDir "normal_launch.stdout.log") `
    (Join-Path $evidenceDir "normal_launch.stderr.log") $TimeoutSeconds $smokeAppData
if ($normal.TimedOut) {
    Fail "正常启动探测超时"
}
if ($normal.ExitCode -ne 0) {
    Fail "正常启动探测退出码 $($normal.ExitCode)（应为 0）"
}
if (($normal.StdOut + "`n" + $normal.StdErr) -match 'SCRIPT ERROR') {
    Fail "正常启动探测出现 SCRIPT ERROR"
}

$smoke = Invoke-DotNetProcess $exePath @(
    "--headless", "--fixed-fps", "60", "res://scenes/demo/attack_hit_demo.tscn"
) $exportDir (Join-Path $evidenceDir "gameplay_smoke.stdout.log") `
    (Join-Path $evidenceDir "gameplay_smoke.stderr.log") $TimeoutSeconds $smokeAppData
if ($smoke.TimedOut) {
    Fail "玩法烟测超时（> $TimeoutSeconds 秒）"
}
if ($smoke.ExitCode -ne 0) {
    Fail "玩法烟测进程退出码 $($smoke.ExitCode)（应为 0）"
}

$text = $smoke.StdOut
$buildInfoHash = (Get-Sha256Hex $buildInfoPath).ToLowerInvariant()
if ($text -notmatch "(?m)^SMOKE build_info_sha256=$buildInfoHash\s*$" -or
    $text -notmatch '(?m)^SMOKE assert build_overlay=pass\s*$') {
    Fail "包内构建标识、F2 叠加层或随包文件不一致"
}
if ($text -match '(?m)^SMOKE FAIL') {
    Fail "游戏内断言失败（见 gameplay_smoke.stdout.log）"
}
if ($text -notmatch '(?m)^SMOKE runtime exported=true') {
    Fail "烟测不是从导出版 EXE 启动（缺少 SMOKE runtime exported=true）"
}

$moveMatch = [regex]::Match($text, '(?m)^SMOKE assert move=pass delta_x=([0-9]+(?:\.[0-9]+)?)\b')
if (-not $moveMatch.Success) {
    Fail "缺少横向移动证据（SMOKE assert move=pass）"
}
$moveDelta = [double]$moveMatch.Groups[1].Value
if ($moveDelta -lt 64.0) {
    Fail "玩家横向移动不足：delta_x=$moveDelta（阈值 64）"
}

$meleeMatch = [regex]::Match(
    $text, '(?m)^SMOKE assert melee=pass hits=(\d+) enemy_health=(\d+)->(\d+)'
)
if (-not $meleeMatch.Success) {
    Fail "缺少近战命中证据（SMOKE assert melee=pass）"
}
$meleeHits = [int]$meleeMatch.Groups[1].Value
$healthBefore = [int]$meleeMatch.Groups[2].Value
$healthAfter = [int]$meleeMatch.Groups[3].Value
if ($meleeHits -lt 1 -or $healthAfter -ge $healthBefore) {
    Fail "近战未造成真实伤害：hits=$meleeHits health=$healthBefore->$healthAfter"
}

$packMatch = [regex]::Match(
    $text,
    '(?m)^SMOKE assert pack=pass required=(\d+) excluded=(\d+) missing=\[\] leaked=\[\] main_scene_ok=true json_required=(\d+)'
)
if (-not $packMatch.Success) {
    Fail "包内资源断言未通过（缺少 pack=pass / missing=[] / leaked=[] / main_scene_ok=true / json_required）"
}
$packJsonRequired = [int]$packMatch.Groups[3].Value
$jsonVerifiedMatch = [regex]::Match($text, '(?m)^SMOKE assert pack_json_verified=(\d+)\s*$')
if (-not $jsonVerifiedMatch.Success) {
    Fail "缺少 JSON 实际读取并解析的证据（SMOKE assert pack_json_verified=<n>）"
}
$jsonVerified = [int]$jsonVerifiedMatch.Groups[1].Value
if ($packJsonRequired -le 0 -or $jsonVerified -ne $packJsonRequired) {
    Fail "JSON 实解析数量不符：json_verified=$jsonVerified json_required=$packJsonRequired"
}
if ($text -notmatch '(?m)^SMOKE PASS\s*$') {
    Fail "缺少 SMOKE PASS"
}
if ($text -notmatch '(?m)^DEMO PASS\s*$') {
    Fail "缺少 DEMO PASS（三次独立命中未全部发生）"
}

$runSmoke = Invoke-DotNetProcess $exePath @(
    "--headless", "--fixed-fps", "60", "res://scenes/demo/run_flow_smoke.tscn", "--", $smokeSaveRoot
) $exportDir (Join-Path $evidenceDir "run_flow_smoke.stdout.log") `
    (Join-Path $evidenceDir "run_flow_smoke.stderr.log") $TimeoutSeconds $smokeAppData
if ($runSmoke.TimedOut) {
    Fail "真实入口 24 节点烟测超时（> $TimeoutSeconds 秒）"
}
if ($runSmoke.ExitCode -ne 0) {
    Fail "真实入口 24 节点烟测进程退出码 $($runSmoke.ExitCode)（应为 0）"
}
$runSmokeText = $runSmoke.StdOut
if ($runSmokeText -match '(?m)^SMOKE_RUN FAIL' -or $runSmoke.StdErr -match 'SCRIPT ERROR') {
    Fail "真实入口 24 节点烟测失败（见 run_flow_smoke.stdout.log）"
}
if ($runSmokeText -notmatch '(?m)^SMOKE_RUN runtime exported=true' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN title=pass slots=3\s*$' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN invalid_seed=pass\s*$' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN start_weapons=4 weapon=dual_blades\s*$' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN boss_swap floor=1 weapon=bow map=pass\s*$' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN boss_swap floor=2 weapon=staff map=pass\s*$' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN route_nodes=24\b' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN restart currency=99 health=30\s*$' -or
    $runSmokeText -notmatch '(?m)^SMOKE_RUN PASS\s*$') {
    Fail "真实入口 24 节点烟测缺少关键通关/重开证据（见 run_flow_smoke.stdout.log）"
}

$fixture = [regex]::Match($runSmokeText, '(?m)^SMOKE_RUN cold_fixture m=([1-9]\d*) run_id=([a-f0-9]{32})\s*$')
if (-not $fixture.Success) {
    Fail "缺少同种子重开后的战前检查点"
}
$earned = $fixture.Groups[1].Value
$runIdForResume = $fixture.Groups[2].Value
if ($runSmokeText -notmatch "(?m)^SMOKE_RUN settlement=pass m=$earned\s*$") {
    Fail "终局入账证据与冷启动夹具的 M 不一致"
}
Add-Content -LiteralPath $commandsLog -Value "cold_resume: '$exePath' --headless --fixed-fps 60 res://scenes/demo/run_flow_smoke.tscn -- '$smokeSaveRoot' $earned $runIdForResume (cwd=$exportDir)" -Encoding UTF8
$coldResume = Invoke-DotNetProcess $exePath @(
    "--headless", "--fixed-fps", "60", "res://scenes/demo/run_flow_smoke.tscn",
    "--", $smokeSaveRoot, $earned, $runIdForResume
) $exportDir (Join-Path $evidenceDir "cold_resume.stdout.log") `
    (Join-Path $evidenceDir "cold_resume.stderr.log") $TimeoutSeconds $smokeAppData
if ($coldResume.TimedOut -or $coldResume.ExitCode -ne 0 -or $coldResume.StdErr -match 'SCRIPT ERROR' -or
    $coldResume.StdOut -notmatch '(?m)^SMOKE_RUN runtime exported=true' -or
    $coldResume.StdOut -notmatch '(?m)^SMOKE_RUN title=pass slots=3\s*$' -or
    $coldResume.StdOut -notmatch "(?m)^SMOKE_RUN cold_resume=pass m=$earned run_id=$runIdForResume\s*$") {
    Fail "冷启动读档未恢复已入账 M 和战前地图（见 cold_resume 日志）"
}

$exeHash = Get-Sha256Hex $exePath
@(
    "P0 Windows export gameplay smoke",
    "run_id=$RunId",
    "project_root=$projectRoot",
    "godot=$godotSource",
    "godot_version=$godotVersion",
    "exe=$exePath",
    "exe_bytes=$($exeItem.Length)",
    "raw_bytes=$($sizeMetrics.raw_bytes)",
    "engine_bytes=$($sizeMetrics.engine_bytes)",
    "content_bytes=$($sizeMetrics.content_bytes)",
    "max_content_bytes=$($sizeMetrics.max_content_bytes)",
    "headroom_bytes=$($sizeMetrics.headroom_bytes)",
    "exe_sha256=$exeHash",
    "build_info_sha256=$buildInfoHash",
    "export_exit=$exportExit",
    "normal_launch_exit=$($normal.ExitCode)",
    "gameplay_smoke_exit=$($smoke.ExitCode)",
    "run_flow_smoke_exit=$($runSmoke.ExitCode)",
    "cold_resume_exit=$($coldResume.ExitCode)",
    "settled_m=$earned",
    "move_delta_x=$moveDelta",
    "melee_hits=$meleeHits",
    "enemy_health=$healthBefore->$healthAfter",
    "pack_required=$($packMatch.Groups[1].Value)",
    "pack_excluded=$($packMatch.Groups[2].Value)",
    "pack_json_required=$packJsonRequired",
    "pack_json_verified=$jsonVerified",
    "verdict=PASS"
) | Set-Content -LiteralPath $summaryPath -Encoding UTF8

Write-Host ""
Write-Host "SMOKE RUN PASS" -ForegroundColor Green
Write-Host "  content:  $($sizeMetrics.content_bytes) / $($sizeMetrics.max_content_bytes) bytes"
Write-Host "  exe:      $exePath ($($exeItem.Length) bytes)"
Write-Host "  evidence: $evidenceDir"
Write-Host "  exit:     export=$exportExit normal=$($normal.ExitCode) smoke=$($smoke.ExitCode) run_flow_smoke=$($runSmoke.ExitCode) cold_resume=$($coldResume.ExitCode)"
Write-Host "  gameplay: move_delta_x=$moveDelta melee_hits=$meleeHits enemy_health=$healthBefore->$healthAfter"
exit 0
