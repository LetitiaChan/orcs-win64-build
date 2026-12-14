param(
  [string]$DistDir = 'dist',
  [string]$PackageJson = 'package.json',
  [string]$SourceRoot = '.'
)

$ErrorActionPreference = 'Stop'

function Fail([string]$Message) {
  Write-Error $Message
  exit 1
}

$installer = Join-Path $DistDir 'orcs-windows-setup.exe'
$latestYml = Join-Path $DistDir 'latest.yml'
$appExe = Join-Path $DistDir 'win-unpacked/Orcs.exe'
$binDir = Join-Path $DistDir 'win-unpacked/resources/bin'

foreach ($path in @($installer, $latestYml, $appExe, $binDir)) {
  if (-not (Test-Path -LiteralPath $path)) {
    Fail "missing artifact: $path"
  }
}

$pkg = Get-Content -LiteralPath $PackageJson -Raw | ConvertFrom-Json
$yml = Get-Content -LiteralPath $latestYml -Raw
$ymlVersion = [regex]::Match($yml, '(?m)^version:\s*(\S+)\s*$').Groups[1].Value
$ymlSize = [int64][regex]::Match($yml, '(?m)^\s*size:\s*(\d+)\s*$').Groups[1].Value
$ymlSha512 = [regex]::Match($yml, '(?m)^\s*sha512:\s*(\S+)\s*$').Groups[1].Value

if ($ymlVersion -ne $pkg.version) {
  Fail "latest.yml version '$ymlVersion' != package.json '$($pkg.version)'"
}

$versionInfo = (Get-Item -LiteralPath $appExe).VersionInfo
# Upstream 1.4.309+ pins the Windows PE FileVersion to major.minor.0 so the exe and the
# NSIS uninstaller stay byte-identical across patch releases (SignPath signed-PE cache);
# the full version lives in latest.yml, app.asar, and Add/Remove Programs.
$versionParts = $pkg.version.Split([char]'.')
$shortVersion = "$($versionParts[0]).$($versionParts[1]).0"
if ($versionInfo.FileVersion -notlike "$shortVersion*") {
  Fail "Orcs.exe FileVersion '$($versionInfo.FileVersion)' != short version '$shortVersion'"
}
if ($versionInfo.ProductName -ne 'Orcs') {
  Fail "Orcs.exe ProductName '$($versionInfo.ProductName)' != 'Orcs'"
}

$bytes = [IO.File]::ReadAllBytes($appExe)
$peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
$machine = [BitConverter]::ToUInt16($bytes, $peOffset + 4)
if ($machine -ne 0x8664) {
  Fail ("Orcs.exe PE machine 0x{0:X4} != 0x8664" -f $machine)
}

$requiredShims = @(
  'orcs.cmd',
  'orcs.exe',
  'orca.cmd',
  'orca.exe',
  'journal-file-lock.exe',
  'orca-administrator-restart.exe',
  'orca-agent-hook.exe'
)
foreach ($name in $requiredShims) {
  if (-not (Test-Path -LiteralPath (Join-Path $binDir $name))) {
    Fail "missing CLI shim: $name"
  }
}

$mainBundleDir = Join-Path $SourceRoot 'out/main'
# The updater must point at the public Orcs feed, not upstream Orca.
$feedMarker = 'LetitiaChan/orcs-win64-build'
$markerFile = Get-ChildItem -LiteralPath $mainBundleDir -Filter '*.js' -Recurse |
  Where-Object {
    Select-String -LiteralPath $_.FullName -Pattern $feedMarker -SimpleMatch -Quiet
  } |
  Select-Object -First 1
if (-not $markerFile) {
  Fail "Orcs update feed ($feedMarker) missing from $mainBundleDir"
}
if (Select-String -LiteralPath $markerFile.FullName -Pattern 'stablyai/orca/releases/latest/download' -SimpleMatch -Quiet) {
  Fail "updater still points at the upstream Orca feed in $($markerFile.FullName)"
}

$appUpdate = Join-Path $DistDir 'win-unpacked/resources/app-update.yml'
if (Test-Path -LiteralPath $appUpdate) {
  $appUpdateText = Get-Content -LiteralPath $appUpdate -Raw
  if ($appUpdateText -match '(?m)^publisherName:') {
    Fail 'app-update.yml still pins publisherName'
  }
  Write-Host '[verify-win64] publisherName omitted; electron-updater skips signature verification.'
  Write-Host '[verify-win64] app-update.yml:'
  $appUpdateText.TrimEnd().Split("`n") | ForEach-Object { Write-Host "  $_" }
}

$installerSize = (Get-Item -LiteralPath $installer).Length
if ($installerSize -ne $ymlSize) {
  Fail "installer size $installerSize != latest.yml $ymlSize"
}

$sha512 = [Security.Cryptography.SHA512]::Create()
try {
  $actualSha512 = [Convert]::ToBase64String(
    $sha512.ComputeHash([IO.File]::ReadAllBytes($installer))
  )
} finally {
  $sha512.Dispose()
}
if ($actualSha512 -ne $ymlSha512) {
  Fail 'installer sha512 does not match latest.yml'
}

$sha256 = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
$signature = (Get-AuthenticodeSignature -LiteralPath $installer).Status

Write-Host '[verify-win64] OK'
Write-Host "  version:   $($pkg.version)"
Write-Host "  installer: $installerSize bytes"
Write-Host "  sha256:    $sha256"
Write-Host "  signature: $signature"
