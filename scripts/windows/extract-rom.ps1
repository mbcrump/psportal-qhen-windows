<#
.SYNOPSIS
  Extract a ROM archive (PSP '.zip' downloads are frequently 7-Zip archives inside).
.EXAMPLE
  .\extract-rom.ps1 -Archive 'C:\Users\me\Downloads\Exit.zip'
.NOTES
  .NET's ZipFile::OpenRead throws "End of Central Directory record could not be found" for these.
  A 7z archive starts with the bytes 37 7A BC AF 27 1C ("7z").
#>
param(
  [Parameter(Mandatory=$true)][string]$Archive,
  [string]$OutDir
)
$cfg = Join-Path $PSScriptRoot 'config.ps1'
if (Test-Path $cfg) { . $cfg }
$sevenZip = if ($env:SEVENZIP) { $env:SEVENZIP } else { 'C:\Program Files\7-Zip\7z.exe' }
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Archive)) { throw "not found: $Archive" }
if (-not (Test-Path -LiteralPath $sevenZip))  { throw "7-Zip not found at $sevenZip (set `$env:SEVENZIP)" }
if (-not $OutDir) {
    $name = [IO.Path]::GetFileNameWithoutExtension($Archive) -replace '[^\w\-]', '_'
    $OutDir = Join-Path (Split-Path -Parent $Archive) $name
}

& $sevenZip x $Archive "-o$OutDir" -y | ForEach-Object { "  $_" }
if ($LASTEXITCODE -ne 0) { throw "7z exit code $LASTEXITCODE" }
"extracted to: $OutDir"
Get-ChildItem -LiteralPath $OutDir -Recurse |
    Select-Object FullName, Length | Format-Table -AutoSize
