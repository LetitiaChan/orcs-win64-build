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

$installer = Join-Path $DistDir 'orca-windows-setup.exe'
$latestYml = Join-Path $DistDir 'latest.yml'
$appExe = Join-Path $DistDir 'win-unpacked/Codebuddy.exe'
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
if ($versionInfo.FileVersion -notlike "$($pkg.version)*") {
  Fail "Codebuddy.exe FileVersion '$($versionInfo.FileVersion)' != '$($pkg.version)'"
}
if ($versionInfo.ProductName -ne 'Codebuddy') {
  Fail "Codebuddy.exe ProductName '$($versionInfo.ProductName)' != 'Codebuddy'"
}

$bytes = [IO.File]::ReadAllBytes($appExe)
$peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
$machine = [BitConverter]::ToUInt16($bytes, $peOffset + 4)
if ($machine -ne 0x8664) {
  Fail ("Codebuddy.exe PE machine 0x{0:X4} != 0x8664" -f $machine)
}

$requiredShims = @(
  'codebuddy.cmd',
  'codebuddy.exe',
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
$disabledMarker = 'Updates are disabled in this Codebuddy build.'
$markerFile = Get-ChildItem -LiteralPath $mainBundleDir -Filter '*.js' -Recurse |
  Where-Object {
    Select-String -LiteralPath $_.FullName -Pattern $disabledMarker -SimpleMatch -Quiet
  } |
  Select-Object -First 1
if (-not $markerFile) {
  Fail "updater-disabled marker missing from $mainBundleDir"
}

$appUpdate = Join-Path $DistDir 'win-unpacked/resources/app-update.yml'
if (Test-Path -LiteralPath $appUpdate) {
  $appUpdateText = Get-Content -LiteralPath $appUpdate -Raw
  if ($appUpdateText -match '(?m)^publisherName:') {
    Fail 'app-update.yml still pins publisherName'
  }
  if ($appUpdateText -notmatch 'verifyUpdateCodeSignature:\s*false') {
    Write-Warning 'verifyUpdateCodeSignature is not present in app-update.yml'
  }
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
