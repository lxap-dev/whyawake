# Plain asserts, so the tests run the same in Windows PowerShell 5.1 and PowerShell 7 without modules.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\whyawake.ps1"
$script:count = 0
function Assert-Equal($Actual, $Expected, $Name) {
    if ("$Actual" -cne "$Expected") { throw "$Name`: expected '$Expected', got '$Actual'" }
    $script:count++
}
function New-WakeXml($Fields) {
    $all = @{ SleepTime = '2026-01-02T01:00:00.1234567Z'; WakeTime = '2026-01-02T03:30:00.1234567Z'; EffectiveState = '4'; WakeSourceType = '0' } + $Fields
    '<Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event"><EventData>' + (($all.GetEnumerator() | ForEach-Object { "<Data Name='$($_.Key)'>$($_.Value)</Data>" }) -join '') + '</EventData></Event>'
}

$wake = ConvertFrom-WakeEvent -Xml (New-WakeXml @{})
Assert-Equal $wake.Cause 'Unknown' 'no source'
Assert-Equal $wake.Minutes 150 'duration'
Assert-Equal $wake.State 'sleep' 'state'
$wake = ConvertFrom-WakeEvent -Xml (New-WakeXml @{ WakeSourceText = 'Intel Ethernet' })
Assert-Equal "$($wake.Cause)|$($wake.Detail)" 'Device|Intel Ethernet' 'device'
$wake = ConvertFrom-WakeEvent -Xml (New-WakeXml @{ WakeTimerOwner = 'svchost.exe'; WakeTimerContext = 'Backup task' })
Assert-Equal "$($wake.Cause)|$($wake.Detail)" 'Timer|svchost.exe, Backup task' 'timer'
$wake = ConvertFrom-WakeEvent -Xml ((New-WakeXml @{}).Replace("'WakeSourceType'>0", "'WakeSourceType'>1")) -Message "Titel`r`n`r`nReaktivierungsquelle: Netzschalter"
Assert-Equal "$($wake.Cause)|$($wake.Detail)" 'Other|Reaktivierungsquelle: Netzschalter' 'falls back to the Windows message'

$german = 'Maximum der Einstellung: 0xffffffff', 'Index der aktuellen Wechselstromeinstellung: 0x00000000', 'Index der aktuellen Gleichstromeinstellung: 0x00000258'
$english = 'Maximum Possible Setting: 0xffffffff', 'Current AC Power Setting Index: 0x00000000', 'Current DC Power Setting Index: 0x00000258'
foreach ($text in $german, $english) {
    $setting = ConvertFrom-PowerSetting $text
    Assert-Equal "$($setting.AC)|$($setting.Battery)" '0|600' 'power setting'
}
Assert-Equal ($null -eq (ConvertFrom-PowerSetting 'error')) $true 'unreadable setting'

$requests = @(ConvertFrom-PowerRequest 'DISPLAY:', 'Keine.', '', 'SYSTEM:', '[DRIVER] Realtek Audio (HDAUDIO\X)', 'An audio stream is currently in use.', '[PROCESS] \Device\a\chrome.exe', '', 'AWAYMODE:', 'None.')
Assert-Equal $requests.Count 2 'request count'
Assert-Equal "$($requests[0].Blocks)|$($requests[0].Type)|$($requests[0].Reason)" 'SYSTEM|DRIVER|An audio stream is currently in use.' 'request'
Assert-Equal @(ConvertFrom-PowerRequest 'DISPLAY:', 'None.').Count 0 'no requests'

# Real output of a German PC.
$requests = @(ConvertFrom-PowerRequest 'SYSTEM:', '[DRIVER] USB Audio Device (USB\VID_03F0&PID_018B&MI_00\7&360de412&0&0000)', 'Ein Audiostream wird derzeit verwendet.', '[DRIVER] Legacykernelaufrufer', '', 'AWAYMODE:', '[PROCESS] \Device\HarddiskVolume3\Users\me\Spotify\Spotify.exe', 'Background Audio Playback')
Assert-Equal (Format-Blocker $requests[0]) 'USB Audio Device keeps the PC awake. Reason: Ein Audiostream wird derzeit verwendet.' 'driver text'
Assert-Equal (Format-Blocker $requests[1]) 'Legacykernelaufrufer keeps the PC awake.' 'driver without reason'
Assert-Equal (Format-Blocker $requests[2]) 'Spotify.exe keeps the PC running in the background instead of sleeping. Reason: Background Audio Playback' 'process text'
$wake = ConvertFrom-WakeEvent -Xml (New-WakeXml @{ WakeTimerOwner = '\Device\HarddiskVolume3\Windows\System32\svchost.exe'; WakeTimerContext = 'SystemEventsBroker' })
Assert-Equal $wake.Detail 'svchost.exe, SystemEventsBroker' 'timer without device path'

$report = powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\..\whyawake.ps1" -Json | Out-String | ConvertFrom-Json
Assert-Equal $report.Version $WhyAwakeVersion 'json output on this PC'
"$script:count checks passed"
