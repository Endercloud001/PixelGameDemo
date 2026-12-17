param([string]$Godot = 'E:/Godot_4.3/Godot_v4.3-stable_win64_console.exe',
      [switch]$Play, [switch]$Compact, [switch]$OnlyFailing)
$ErrorActionPreference = 'Stop'
$dir = [IO.Path]::GetFullPath("$PSScriptRoot/../../reports/stage7-g2-wardens")
New-Item -ItemType Directory -Force -Path $dir | Out-Null
if ($Play) {
    & $Godot --path $PSScriptRoot
    exit $LASTEXITCODE
}
foreach ($phase in @('scan','measure','capture')) {
    $flags = if ($phase -eq 'capture') { @('--disable-vsync','--fixed-fps','60','--quit-after','600') } else { @('--headless','--quit-after','2') }
    $log = "$dir/$phase.log"
    & $Godot --path $PSScriptRoot @flags -- $phase $dir *> $log
    $code = $LASTEXITCODE
    "$Godot --path $PSScriptRoot $flags -- $phase $dir exit=$code" | Add-Content "$dir/commands.txt"
    if ($code -ne 0 -or (Select-String -Path $log -Pattern 'ERROR|SCRIPT ERROR')) {
        Get-Content $log -TotalCount 8
        throw "$phase failed"
    }
    if (!$OnlyFailing) { Write-Output "$phase exit=$code" }
}
foreach ($mode in @('Alternate','Volley','Stagger')) {
    for ($i=0; $i -lt 180; $i++) {
        if (!(Test-Path ("$dir/{0}_{1:D3}.png" -f $mode,$i))) { throw "missing $mode $i" }
    }
}
if ((Import-Csv "$dir/routes.csv").Count -ne 252) { throw 'missing routes' }
if (!$Compact -and !$OnlyFailing) { Get-Content "$dir/measure.log" -Tail 1 }
