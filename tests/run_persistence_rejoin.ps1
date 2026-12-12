param([Parameter(Mandatory=$true)][string]$Godot, [switch]$Shared)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$mode = if ($Shared) { 'shared' } else { 'individual' }
$work = Join-Path $env:TEMP "pbz-batch02-persistence-$mode-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $work | Out-Null
$running = @()
$token = [guid]::NewGuid().ToString('N').Substring(0,6)
function Start-Role([string]$role, [bool]$returning) {
  $profile = if ($role -eq 'host_play') { "b02h_$token" } else { "b02c_$token" }
  $label = if ($returning) { 'return' } elseif ($role -eq 'host_play') { 'host' } else { 'first' }
  $args = @('--headless','--path',"`"$project`"",'res://tests/probes/persistence_rejoin_probe.tscn','--',"--profile=$profile",'--provider=enet',"--e2e-role=$role","--e2e-dir=$work")
  if ($Shared) { $args += '--e2e-shared' }
  if ($returning) { $args += '--e2e-return' }
  Start-Process -FilePath $Godot -ArgumentList $args -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $work "$label.out") -RedirectStandardError (Join-Path $work "$label.err")
}
try {
  $hostProcess = Start-Role 'host_play' $false; $running += $hostProcess
  Start-Sleep -Seconds 2
  $firstProcess = Start-Role 'client_play' $false; $running += $firstProcess
  if (-not $firstProcess.WaitForExit(90000)) { throw 'First client timed out' }
  $reserveDeadline = (Get-Date).AddSeconds(35)
  while (-not (Test-Path (Join-Path $work 'mark_reserved.txt')) -and (Get-Date) -lt $reserveDeadline -and -not $hostProcess.HasExited) { Start-Sleep -Milliseconds 200 }
  if (-not (Test-Path (Join-Path $work 'mark_reserved.txt'))) { throw 'Host did not reserve client' }
  Start-Sleep -Seconds 7 # profile heartbeat lock after deliberate kill
  $returnProcess = Start-Role 'client_play' $true; $running += $returnProcess
  if (-not $returnProcess.WaitForExit(85000)) { throw 'Returning client timed out' }
  if (-not $hostProcess.WaitForExit(15000)) { throw 'Host timed out' }
  $hostOk = Select-String -LiteralPath (Join-Path $work 'host.out') -SimpleMatch 'RESULT host_play PASS' -Quiet
  $clientOk = Select-String -LiteralPath (Join-Path $work 'return.out') -SimpleMatch 'RESULT client_play PASS' -Quiet
  Write-Output "PERSISTENCE $mode host=$hostOk return=$clientOk logs=$work"
  if (-not ($hostOk -and $clientOk)) { exit 1 }
} finally {
  foreach ($p in $running) { if (-not $p.HasExited) { $p.Kill() } }
}
