<#
.SYNOPSIS
  Exports the standalone Windows build (preset "Windows Desktop") and checks its contents.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\export_windows.ps1 -Godot "C:\path\Godot_v4.7.2-stable_mono_win64_console.exe"
.EXAMPLE
  # Export and package build\<Game>-v<version>-Batch06-Windows.zip (+ .sha256) for a playtest release
  # (add -Revision 2 for build\<Game>-v<version>-Batch06-Windows-r2.zip):
  powershell -ExecutionPolicy Bypass -File tools\export_windows.ps1 -Godot "C:\path\Godot_..._console.exe" -Zip -ZipSuffix Batch06
.NOTES
  Output: build\windows\ (<Game>.exe, <Game>.pck, EOS runtime DLLs), where <Game> is
  product/executable_name (PBZ for Painting Ball Z) or, when that is empty, the game name
  (application/config/name), without characters Windows forbids in file names. Copy the
  whole folder to another PC. The real config\eos_credentials.cfg is packed into <Game>.pck; the
  export stops if it is missing or still has placeholders (use -AllowMissingCredentials only for
  offline UI test builds). Values are never printed. Requires the Godot 4.7.2 mono export templates,
  Python 3, and the Microsoft Visual C++ 2015-2022 x64 runtime installed on this PC (bundled
  app-locally into the build).
  -Zip packages the build folder as <Game>-v<version>[-<ZipSuffix>]-Windows[-r<Revision>].zip next to it, inside a
  top-level folder of the same name, writes its SHA-256 to <zip>.sha256 and checks that the archive
  holds only the expected files (no standalone credentials, config or key files).
#>
param(
  [Parameter(Mandatory = $true)][string]$Godot,
  [string]$Output = "",
  [switch]$AllowMissingCredentials,
  [string]$VcRuntimeDir = (Join-Path $env:SystemRoot "System32"),
  [switch]$Zip,
  [string]$ZipSuffix = "",
  [int]$Revision = 0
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
$version = Get-ProjectValue "config/version"
$studio = Get-ProjectValue "studio_name"
# Executable and package names follow product/executable_name (PBZ: PBZ.exe), else the game name
# (MFT Batch 06 Task 47): no file to edit on a rename. Same rule as Product.executable_name().
$exeName = Get-ProjectValue "executable_name"
if ($exeName.Trim() -eq "") { $exeName = $gameName }
$exeBase = ($exeName -replace '[\\/:*?"<>|]', '').Trim().TrimEnd('.')
if ($exeBase -eq "") { $exeBase = "Game" }
if ($Output -eq "") { $Output = "build\windows\$exeBase.exe" }
$parts = @($version.Split(".") | ForEach-Object { [int]($_ -replace "[^0-9]", "0") })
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
# install does not have (Batch 01 laptop playtest). Ship it app-locally next to the exe; Windows
# searches the application folder first. Source: this PC's installed runtime (or -VcRuntimeDir).
foreach ($dll in $VcRuntimeDlls) {
  $src = Join-Path $VcRuntimeDir $dll
  if (-not (Test-Path $src)) { throw "Visual C++ runtime file $src not found. Install the Microsoft Visual C++ Redistributable (x64) on this PC or pass -VcRuntimeDir." }
  $sig = Get-AuthenticodeSignature $src
  if ($sig.Status -ne "Valid" -or $sig.SignerCertificate.Subject -notmatch "Microsoft") { throw "$src is not validly signed by Microsoft." }
  Copy-Item $src (Join-Path $outDir $dll) -Force
}
Write-Host "Bundled Visual C++ runtime $((Get-Item (Join-Path $outDir 'vcruntime140.dll')).VersionInfo.FileVersion): $($VcRuntimeDlls -join ', ')"

$outBase = [System.IO.Path]::GetFileNameWithoutExtension($outFile)
$required = @("$outBase.exe", "$outBase.pck", "EOSSDK-Win64-Shipping.dll", "libeosg.windows.template_release.x86_64.dll", "xaudio2_9redist.dll") + $VcRuntimeDlls
$missing = $required | Where-Object { -not (Test-Path (Join-Path $outDir $_)) }
if ($missing) { throw "Export incomplete; missing: $($missing -join ', ')" }

# Every DLL import must be satisfied by clean Windows or by a file in the build folder.
& python -I (Join-Path $project "tools\check_dll_dependencies.py") $outDir
if ($LASTEXITCODE -ne 0) { throw "The build depends on DLLs that a clean Windows installation does not provide (see above)." }
Get-ChildItem $outDir | Select-Object Name, Length | Format-Table -AutoSize
Write-Host "Export OK: $outDir"

if ($Zip) {
  # Only the files this export produced may ship (a stale exe from an earlier name, a log or a
  # config file would otherwise end up in the archive).
  $extra = Get-ChildItem $outDir -Force | Where-Object { $required -notcontains $_.Name } | ForEach-Object { $_.Name }
  if ($extra) { throw "Unexpected files in $outDir (remove them, then export again): $($extra -join ', ')" }
  $packageName = "$exeBase-v$version" + $(if ($ZipSuffix -ne "") { "-$ZipSuffix" } else { "" }) + "-Windows" + $(if ($Revision -gt 0) { "-r$Revision" } else { "" })
  $packageRoot = Split-Path -Parent $outDir
  $zipPath = Join-Path $packageRoot "$packageName.zip"
  if (Test-Path $zipPath) { throw "$zipPath already exists; use -Revision <N> (or another -ZipSuffix) instead of overwriting a published package." }
  # Entries are added one by one with "/" separators (Windows PowerShell's ZipFile.CreateFromDirectory
  # writes "\", which other tools may not read as folders).
  Add-Type -AssemblyName System.IO.Compression
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $writer = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
  try {
    foreach ($file in $required) {
      [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($writer, (Join-Path $outDir $file), "$packageName/$file", [System.IO.Compression.CompressionLevel]::Optimal)
    }
  } finally {
    $writer.Dispose()
  }
  # Verify: readable archive, exactly the expected files under one top-level folder, no standalone
  # credentials/config/key files (the restricted game-client values are packed inside the .pck).
  $archive = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
  try {
    $names = @($archive.Entries | ForEach-Object { $_.FullName })
    foreach ($entry in $archive.Entries) { $stream = $entry.Open(); $stream.CopyTo([System.IO.Stream]::Null); $stream.Close() }
  } finally {
    $archive.Dispose()
  }
  $expected = @($required | ForEach-Object { "$packageName/$_" })
  $unexpected = $names | Where-Object { $expected -notcontains $_ }
  $absent = $expected | Where-Object { $names -notcontains $_ }
  if ($unexpected -or $absent) { throw "Package content mismatch. Unexpected: $($unexpected -join ', '). Missing: $($absent -join ', ')." }
  if ($names | Where-Object { $_ -match '(?i)\.(cfg|ini|json|key|pem|env)$|credential|secret' }) { throw "The package contains a configuration or credential file." }
  $hash = (Get-FileHash -Algorithm SHA256 $zipPath).Hash.ToLower()
  [System.IO.File]::WriteAllText("$zipPath.sha256", "$hash  $packageName.zip`n", (New-Object System.Text.UTF8Encoding $false))
  Write-Host "Package OK: $zipPath ($([math]::Round((Get-Item $zipPath).Length / 1MB, 1)) MB, $($names.Count) files, SHA-256 $hash)"
}
