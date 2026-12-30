<#
.SYNOPSIS
  Push a big file to the Portal with Windows adb.exe, working around silent adb-push truncation.
.DESCRIPTION
  On the Portal's USB link `adb push` of large files reports "1 file pushed" but the file lands
  truncated (141 MB -> 364 KB) or not at all; a 50 MB push arrived complete.
  This splits the file into <=45 MB parts, pushes each to /data/local/tmp, checks the on-device size,
  appends it to the destination on the device, deletes the part, and finally compares md5sums.
  Peak extra device storage = one part.
.EXAMPLE
  .\push-large-file.ps1 -Iso 'C:\Users\me\Downloads\Game (USA).iso' -DestName 'game'
#>
param(
  [Parameter(Mandatory=$true)][string]$Iso,
  [Parameter(Mandatory=$true)][string]$DestName,
  [int]$ChunkMB = 45,
  [string]$DestDir = '/sdcard/PSP/ISO'
)
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
if (-not $env:ADB) { $env:ADB = 'adb' }
$adb = $env:ADB
$ErrorActionPreference = 'Continue'

if (-not (Test-Path -LiteralPath $Iso)) { throw "not found: $Iso" }
$remote = "$DestDir/$DestName.iso"
$md5 = (Get-FileHash -LiteralPath $Iso -Algorithm MD5).Hash.ToLower()
$want = (Get-Item -LiteralPath $Iso).Length
"local: size=$want md5=$md5 -> $remote"
& $adb shell df -h /data 2>$null | ForEach-Object { "  $_" }
& $adb shell mkdir -p $DestDir 2>$null | Out-Null

$partDir = Join-Path $env:TEMP "qhen-parts-$DestName"
Remove-Item -LiteralPath $partDir -Recurse -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $partDir | Out-Null

# --- split locally -----------------------------------------------------------
$fs = [IO.File]::OpenRead($Iso); $buf = New-Object byte[] (1MB)
$chunk = $ChunkMB * 1MB
$i = 0; $out = $null; $written = 0; $parts = @()
while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
    if ($out -eq $null -or $written -ge $chunk) {
        if ($out) { $out.Close() }; $i++
        $p = Join-Path $partDir ("p{0:D3}.bin" -f $i); $parts += $p
        $out = [IO.File]::Create($p); $written = 0
    }
    $out.Write($buf, 0, $n); $written += $n
}
if ($out) { $out.Close() }
$fs.Close()
"split into $($parts.Count) parts of <=$ChunkMB MB"

# --- push + append one part at a time ---------------------------------------
$first = $true
foreach ($p in $parts) {
    $name = Split-Path $p -Leaf
    $psize = (Get-Item -LiteralPath $p).Length
    & $adb push $p "/data/local/tmp/$name" 2>$null | Out-Null
    $sz = ((& $adb shell stat -c %s "/data/local/tmp/$name" 2>$null) | Out-String).Trim()
    if ($sz -ne "$psize") {
        "SIZE MISMATCH ${name}: device=$sz want=$psize - aborting"
        break
    }
    $redir = if ($first) { '>' } else { '>>' }
    & $adb shell "cat /data/local/tmp/$name $redir $remote" 2>$null | Out-Null
    & $adb shell rm -f "/data/local/tmp/$name" 2>$null | Out-Null
    Remove-Item -LiteralPath $p -Force
    $first = $false
    "  $name ok"
}

# --- verify -----------------------------------------------------------------
$dsize = ((& $adb shell stat -c %s $remote 2>$null) | Out-String).Trim()
$dmd5  = (((& $adb shell md5sum $remote 2>$null) | Out-String).Trim() -split '\s+')[0]
"device: size=$dsize md5=$dmd5"
"size match: $($dsize -eq "$want")   md5 match: $($dmd5 -eq $md5)"
Remove-Item -LiteralPath $partDir -Recurse -ErrorAction SilentlyContinue
