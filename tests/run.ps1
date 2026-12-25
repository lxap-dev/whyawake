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

$report = powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\..\whyawake.ps1" -Json | Out-String | ConvertFrom-Json
Assert-Equal $report.Version '0.1.0' 'json output on this PC'
"$script:count checks passed"
