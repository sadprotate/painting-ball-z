<#
.SYNOPSIS
  Exports the standalone Windows build (preset "Windows Desktop") and checks its contents.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\export_windows.ps1 -Godot "C:\path\Godot_v4.7.2-stable_mono_win64_console.exe"
.NOTES
  Output: build\windows\ (MFT.exe, MFT.pck, EOS runtime DLLs). Copy the whole folder to another PC.
  The real config\eos_credentials.cfg is packed into MFT.pck; the export stops if it is missing or
  still has placeholders (use -AllowMissingCredentials only for offline UI test builds).
  Values are never printed. Requires the Godot 4.7.2 mono export templates, Python 3, and the
  Microsoft Visual C++ 2015-2022 x64 runtime installed on this PC (bundled app-locally into the build).
#>
param(
  [Parameter(Mandatory = $true)][string]$Godot,
  [string]$Output = "build\windows\MFT.exe",
  [switch]$AllowMissingCredentials,
  [string]$VcRuntimeDir = (Join-Path $env:SystemRoot "System32")
)
$VcRuntimeDlls = @("vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll")
$ErrorActionPreference = "Stop"
$project = Split-Path -Parent $PSScriptRoot
Set-Location $project

$cfg = Join-Path $project "config\eos_credentials.cfg"
$problems = @()
if (-not (Test-Path $cfg)) {
  $problems += "config\eos_credentials.cfg does not exist"
} else {
  $text = Get-Content $cfg -Raw
  foreach ($key in "product_id", "sandbox_id", "deployment_id", "client_id", "client_secret") {
    $m = [regex]::Match($text, "(?m)^\s*$key\s*=\s*""([^""]*)""")
    if (-not $m.Success -or $m.Groups[1].Value.Trim() -eq "" -or $m.Groups[1].Value.StartsWith("YOUR_")) { $problems += "$key missing" }
  }
}
if ($problems.Count -gt 0) {
  $msg = "EOS credentials not ready: " + ($problems -join ", ")
  if ($AllowMissingCredentials) { Write-Warning "$msg. Exporting anyway; this build cannot sign in." }
  else { throw "$msg. Fill config\eos_credentials.cfg (see config\eos_credentials.example.cfg) or pass -AllowMissingCredentials." }
}

# Copy product identity from project.godot (the single source) into the export preset, so the
# exe's file properties always match. Godot does not apply plugin option overrides in CLI exports.
$projectText = [System.IO.File]::ReadAllText((Join-Path $project "project.godot"))
function Get-ProjectValue([string]$key) {
  $m = [regex]::Match($projectText, "(?m)^$([regex]::Escape($key))=""([^""]*)""")
  if ($m.Success) { return $m.Groups[1].Value } else { return "" }
}
$gameName = Get-ProjectValue "config/name"
$studio = Get-ProjectValue "studio_name"
$parts = @((Get-ProjectValue "config/version").Split(".") | ForEach-Object { [int]($_ -replace "[^0-9]", "0") })
while ($parts.Count -lt 4) { $parts += 0 }
$numericVersion = ($parts[0..3] -join ".")
$presetPath = Join-Path $project "export_presets.cfg"
$preset = [System.IO.File]::ReadAllText($presetPath)
$metadata = [ordered]@{
  "application/product_name" = $gameName; "application/file_description" = $gameName
  "application/company_name" = $studio; "application/file_version" = $numericVersion
  "application/product_version" = $numericVersion
}
foreach ($key in $metadata.Keys) {
  $line = "$key=""$($metadata[$key])"""
  $pattern = "(?m)^$([regex]::Escape($key))=.*$"
  if ([regex]::IsMatch($preset, $pattern)) { $preset = [regex]::Replace($preset, $pattern, $line) }
  else { $preset = $preset.Replace("[preset.0.options]`n", "[preset.0.options]`n`n$line") }
}
[System.IO.File]::WriteAllText($presetPath, $preset.Replace("[preset.0.options]`n`n`n", "[preset.0.options]`n`n"), (New-Object System.Text.UTF8Encoding $false))
Write-Host "Export metadata: $gameName $numericVersion ($studio)"

$outFile = if ([System.IO.Path]::IsPathRooted($Output)) { $Output } else { Join-Path $project $Output }
$outDir = Split-Path -Parent $outFile
New-Item -ItemType Directory -Force $outDir | Out-Null
Write-Host "Exporting to $outFile ..."
& $Godot --headless --path $project --export-release "Windows Desktop" $outFile
if ($LASTEXITCODE -ne 0) { throw "Godot export failed (exit $LASTEXITCODE)." }

# EOSSDK-Win64-Shipping.dll needs the Microsoft Visual C++ 2015-2022 runtime, which a clean Windows
# install does not have (Batch 01 laptop playtest). Ship it app-locally next to MFT.exe; Windows
# searches the application folder first. Source: this PC's installed runtime (or -VcRuntimeDir).
foreach ($dll in $VcRuntimeDlls) {
  $src = Join-Path $VcRuntimeDir $dll
  if (-not (Test-Path $src)) { throw "Visual C++ runtime file $src not found. Install the Microsoft Visual C++ Redistributable (x64) on this PC or pass -VcRuntimeDir." }
  $sig = Get-AuthenticodeSignature $src
  if ($sig.Status -ne "Valid" -or $sig.SignerCertificate.Subject -notmatch "Microsoft") { throw "$src is not validly signed by Microsoft." }
  Copy-Item $src (Join-Path $outDir $dll) -Force
}
Write-Host "Bundled Visual C++ runtime $((Get-Item (Join-Path $outDir 'vcruntime140.dll')).VersionInfo.FileVersion): $($VcRuntimeDlls -join ', ')"

$required = @("MFT.exe", "MFT.pck", "EOSSDK-Win64-Shipping.dll", "libeosg.windows.template_release.x86_64.dll", "xaudio2_9redist.dll") + $VcRuntimeDlls
$missing = $required | Where-Object { -not (Test-Path (Join-Path $outDir $_)) }
if ($missing) { throw "Export incomplete; missing: $($missing -join ', ')" }

# Every DLL import must be satisfied by clean Windows or by a file in the build folder.
& python -I (Join-Path $project "tools\check_dll_dependencies.py") $outDir
if ($LASTEXITCODE -ne 0) { throw "The build depends on DLLs that a clean Windows installation does not provide (see above)." }
Get-ChildItem $outDir | Select-Object Name, Length | Format-Table -AutoSize
Write-Host "Export OK: $outDir"
