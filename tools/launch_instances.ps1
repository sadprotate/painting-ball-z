<#
.SYNOPSIS
  Launches several game instances (Painting Ball Z) on one PC, each with its own development profile
  (isolated settings + EOS device identity + instance lock), in small tiled windows.
.EXAMPLE
  # From the project folder, with the Godot console executable:
  powershell -ExecutionPolicy Bypass -File tools\launch_instances.ps1 -Count 2 -Godot "C:\path\Godot_v4.7.2-stable_mono_win64_console.exe"
.EXAMPLE
  # With an exported build:
  powershell -ExecutionPolicy Bypass -File tools\launch_instances.ps1 -Count 3 -Exe "build\windows\PBZ.exe"
.NOTES
  -Enet uses the development-only local ENet provider (not EOS); with -Exe it also passes --dev-tools,
  which an exported game needs before it accepts development options.
  -EngineArgs passes extra Godot arguments, e.g. "--headless" or "--quit-after 600".
#>
param(
  [int]$Count = 2,
  [string]$Godot = "",
  [string]$Exe = "",
  [switch]$Enet,
  [string]$EngineArgs = "",
  [int]$Width = 960,
  [int]$Height = 540
)
$project = Split-Path -Parent $PSScriptRoot
if (-not $Exe -and -not $Godot) { throw "Pass -Godot <console exe> or -Exe <exported PBZ.exe>." }
for ($i = 1; $i -le $Count; $i++) {
  $x = 20 + (($i - 1) % 2) * ($Width + 10)
  $y = 20 + [math]::Floor(($i - 1) / 2) * ($Height + 40)
  $engine = "--resolution ${Width}x${Height} --position ${x},${y} $EngineArgs"
  $user = "-- --profile=dev$i"
  if ($Enet) { $user += " --provider=enet" }
  if ($Enet -and $Exe) { $user += " --dev-tools" }  # an exported game accepts development options only with --dev-tools
  if ($Exe) {
    Start-Process -FilePath $Exe -ArgumentList "$engine $user"
  } else {
    Start-Process -FilePath $Godot -ArgumentList "--path `"$project`" $engine $user"
  }
  Write-Host "Started instance $i (profile dev$i)"
  Start-Sleep -Milliseconds 800
}
