# PBZ-149: an automated intelligibility proxy for the announcer lines. The built-in offline Windows
# speech recognizer (System.Speech) hears each finished line and picks the phrase it matches best
# among every call; a line passes when its own phrase wins. Prints "id | expected | heard |
# confidence | PASS/FAIL" and a summary; exit code 1 when any line fails or no recognizer exists.
# This is no substitute for listening (HUMAN TEST REQUIRED); it catches lines processed beyond
# recognition.
#   -Lines  JSON file: [{"id": "...", "phrase": "...", "wav": "<path>"}, ...]
param([Parameter(Mandatory = $true)][string]$Lines)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Speech
$items = Get-Content -Raw -Encoding UTF8 -Path $Lines | ConvertFrom-Json
$info = [System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers() |
	Where-Object { $_.Culture.Name -eq "en-US" } | Select-Object -First 1
if ($null -eq $info) {
	Write-Output "NO RECOGNIZER (en-US)"
	exit 1
}
$choices = New-Object System.Speech.Recognition.Choices
$phrases = @($items | ForEach-Object { $_.phrase } | Sort-Object -Unique)
$choices.Add([string[]]$phrases)
$builder = New-Object System.Speech.Recognition.GrammarBuilder($choices)
$builder.Culture = $info.Culture
$failed = 0
foreach ($item in $items) {
	$engine = New-Object System.Speech.Recognition.SpeechRecognitionEngine($info)
	try {
		$engine.LoadGrammar((New-Object System.Speech.Recognition.Grammar($builder)))
		$engine.SetInputToWaveFile($item.wav)
		$result = $engine.Recognize()
		$heard = if ($null -ne $result) { $result.Text } else { "" }
		$confidence = if ($null -ne $result) { $result.Confidence } else { 0.0 }
		$ok = $heard -eq $item.phrase
		if (-not $ok) { $failed += 1 }
		Write-Output ("{0} | {1} | {2} | {3:N2} | {4}" -f $item.id, $item.phrase, $heard, $confidence, $(if ($ok) { "PASS" } else { "FAIL" }))
	} finally {
		$engine.Dispose()
	}
}
Write-Output ("ANNOUNCER_RECOGNITION {0}/{1} recognized" -f ($items.Count - $failed), $items.Count)
if ($failed -gt 0) { exit 1 }
