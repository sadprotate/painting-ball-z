# Batch 06 performance run: starts tests/probes/perf_probe.tscn (windowed) and samples the process's
# CPU and memory and, when nvidia-smi exists, GPU utilisation once per second, then prints per-phase
# averages next to the probe's own PERF lines. Compare runs only with identical arguments on the same PC.
# Usage: powershell -ExecutionPolicy Bypass -File tests\perf_run.ps1 -Godot "<Godot console exe>" [-Uncapped] [-Seconds 10] [-Out <dir>]
param(
	[Parameter(Mandatory = $true)][string]$Godot,
	[switch]$Uncapped,
	[int]$Seconds = 10,
	[string]$Out = "$env:TEMP\mft_perf",
	[string]$GameProfile = "dev8"
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
New-Item -ItemType Directory -Force $Out | Out-Null
$log = Join-Path $Out "probe.log"
$gargs = @("--path", $root, "--resolution", "1280x720", "res://tests/probes/perf_probe.tscn", "--",
	"--profile=$GameProfile", "--provider=enet", "--perf-sec=$Seconds")
if ($Uncapped) { $gargs += "--perf-uncapped" }
$p = Start-Process -FilePath $Godot -ArgumentList $gargs -RedirectStandardOutput $log -RedirectStandardError (Join-Path $Out "probe.err") -PassThru -WindowStyle Normal
# The *_console.exe wrapper starts the real Godot process as a child; sample that child.
$target = $null
for ($i = 0; $i -lt 50 -and -not $target; $i++) {
	Start-Sleep -Milliseconds 200
	$child = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($p.Id)" -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "Godot*" } | Select-Object -First 1
	$target = if ($child) { Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue } elseif ($Godot -notmatch "_console") { $p } else { $null }
}
if (-not $target) { $target = $p }
$smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
$cores = [Environment]::ProcessorCount
$samples = @()
$lastCpu = $null; $lastT = $null
while (-not $p.HasExited) {
	try {
		$target.Refresh()
		if ($target.HasExited) { break }
		$t = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0
		$cpu = $target.TotalProcessorTime.TotalSeconds
		$gpu = $null
		if ($smi) { $gpu = [double]((& nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits) -split "`n")[0].Trim() }
		if ($lastCpu -ne $null) {
			$samples += [pscustomobject]@{ t = $t; cpu = 100.0 * ($cpu - $lastCpu) / ($t - $lastT) / $cores; ws = $target.WorkingSet64 / 1MB; priv = $target.PrivateMemorySize64 / 1MB; gpu = $gpu }
		}
		$lastCpu = $cpu; $lastT = $t
	} catch { }
	Start-Sleep -Milliseconds 1000
}
$lines = Get-Content $log
$lines | Where-Object { $_ -match "^PERF" } | ForEach-Object { $_ }
$marks = @{}
foreach ($l in $lines) {
	if ($l -match "^PERF_MARK (\S+) (start|end) unix=([0-9.]+)") { $marks["$($Matches[1])_$($Matches[2])"] = [double]$Matches[3] }
}
foreach ($phase in @("menu", "lobby", "match", "match_walk")) {
	if (-not $marks.ContainsKey("${phase}_start")) { continue }
	$in = $samples | Where-Object { $_.t -ge $marks["${phase}_start"] + 1 -and $_.t -le $marks["${phase}_end"] }
	if ($in.Count -eq 0) { continue }
	$c = ($in | Measure-Object cpu -Average).Average
	$w = ($in | Measure-Object ws -Average).Average
	$pv = ($in | Measure-Object priv -Average).Average
	$g = if ($smi) { "{0:N0}" -f ($in | Measure-Object gpu -Average).Average } else { "n/a" }
	"SAMPLED phase={0} cpu_pct_of_all_cores={1:N1} working_set_mb={2:N0} private_mb={3:N0} gpu_util_pct={4} samples={5}" -f $phase, $c, $w, $pv, $g, $in.Count
}
$p.WaitForExit()
"exit=$($p.ExitCode)"
