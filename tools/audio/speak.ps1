# PBZ-149: renders announcer lines with a built-in Windows speech voice (System.Speech, offline)
# to raw 44.1 kHz 16-bit mono WAV files; tools/audio/make_announcer.py writes the list, calls this
# script and stylizes the results (docs/features/audio.md "Announcer").
#   -Lines  JSON file: [{"id": "...", "ssml": "<speak ...>...</speak>"}, ...]
#   -Out    folder for <id>.wav
param(
	[Parameter(Mandatory = $true)][string]$Lines,
	[Parameter(Mandatory = $true)][string]$Out
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Speech
$items = Get-Content -Raw -Encoding UTF8 -Path $Lines | ConvertFrom-Json
$format = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(44100,
	[System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
foreach ($item in $items) {
	$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
	try {
		$synth.SetOutputToWaveFile((Join-Path $Out ($item.id + ".wav")), $format)
		$synth.SpeakSsml($item.ssml)
	} finally {
		$synth.Dispose()
	}
}
