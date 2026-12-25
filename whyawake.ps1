<#
.SYNOPSIS
    Explains why this Windows PC woke up, or why it will not go to sleep.
.DESCRIPTION
    Reads the event log, scheduled tasks and power settings and says in plain English what it found
    and which command fixes it. It changes nothing. Works on every Windows display language.
.PARAMETER Last
    How many past wake-ups to show. Default 5.
.PARAMETER Json
    Print the findings as JSON.
.EXAMPLE
    .\whyawake.ps1
.EXAMPLE
    .\whyawake.ps1 -Last 20
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 500)][int]$Last = 5,
    [switch]$Json
)

$WhyAwakeVersion = '0.1.1'

function Get-ShortName([string]$Name) {
    # "\Device\HarddiskVolume3\Windows\System32\svchost.exe" says no more than "svchost.exe".
    $Name -replace '^\\Device\\.*\\', ''
}

function ConvertFrom-WakeEvent {
    # Uses the raw event fields, because the message text is translated on non-English Windows.
    param([Parameter(Mandatory)][xml]$Xml, [string]$Message)
    $data = @{}
    foreach ($node in $Xml.Event.EventData.Data) { $data[$node.Name] = [string]$node.InnerText }
    $style = [Globalization.DateTimeStyles]::RoundtripKind
    $culture = [Globalization.CultureInfo]::InvariantCulture
    $slept = [datetime]::Parse($data.SleepTime, $culture, $style).ToLocalTime()
    $woke = [datetime]::Parse($data.WakeTime, $culture, $style).ToLocalTime()

    if ($data.WakeTimerOwner) {
        $cause = 'Timer'
        $detail = (@((Get-ShortName $data.WakeTimerOwner), $data.WakeTimerContext) | Where-Object { $_ }) -join ', '
    } elseif ($data.WakeSourceText) {
        $cause = 'Device'
        $detail = $data.WakeSourceText
    } elseif ($data.WakeSourceType -eq '0') {
        $cause = 'Unknown'
        $detail = 'Windows did not record a cause. This is normal after pressing the power button.'
    } else {
        $cause = 'Other'
        $detail = (([string]$Message).Trim() -split '\r?\n')[-1]
    }
    [pscustomobject]@{
        Slept = $slept; Woke = $woke; Minutes = [math]::Round(($woke - $slept).TotalMinutes)
        State = $(if ($data.EffectiveState -eq '5') { 'hibernate' } else { 'sleep' })
        Cause = $cause; Detail = $detail
    }
}

function ConvertFrom-PowerSetting {
    # The labels are translated. The last two hex numbers are always the AC and the battery value.
    param([string[]]$Text)
    $values = [regex]::Matches(($Text -join "`n"), '0x[0-9a-fA-F]{8}')
    if ($values.Count -lt 2) { return $null }
    [pscustomobject]@{
        AC = [Convert]::ToUInt32($values[$values.Count - 2].Value, 16)
        Battery = [Convert]::ToUInt32($values[$values.Count - 1].Value, 16)
    }
}

function ConvertFrom-PowerRequest {
    # Sections look like "SYSTEM:", entries like "[PROCESS] \Device\...\app.exe", then an optional reason line.
    param([string[]]$Text)
    $section = ''
    $current = $null
    foreach ($line in $Text) {
        if ($line -match '^([A-Z]+):\s*$') {
            if ($current) { $current; $current = $null }
            $section = $Matches[1]
        } elseif ($line -match '^\[([^\]]+)\]\s*(.*)$') {
            if ($current) { $current }
            $current = [pscustomobject]@{ Blocks = $section; Type = $Matches[1]; Name = $Matches[2].Trim(); Reason = '' }
        } elseif ($current -and $line.Trim()) {
            $current.Reason = "$($current.Reason) $($line.Trim())".Trim()
        }
    }
    if ($current) { $current }
}

function Format-Blocker($Blocker) {
    $effect = switch ($Blocker.Blocks) {
        'DISPLAY' { 'keeps the screen on' }
        'AWAYMODE' { 'keeps the PC running in the background instead of sleeping' }
        default { 'keeps the PC awake' }
    }
    # Drivers carry a hardware ID in brackets that helps nobody.
    $name = (Get-ShortName $Blocker.Name) -replace '\s*\([A-Z]+\\.*\)$', ''
    "$name $effect.$(if ($Blocker.Reason) { " Reason: $($Blocker.Reason)" })"
}

function Get-WakeReport {
    param([int]$Last)
    $problems = New-Object Collections.Generic.List[string]

    $wakes = @()
    try {
        $filter = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Power-Troubleshooter'; Id = 1 }
        $wakes = @(Get-WinEvent -FilterHashtable $filter -MaxEvents $Last -ErrorAction Stop |
            ForEach-Object { ConvertFrom-WakeEvent -Xml $_.ToXml() -Message $_.Message })
    } catch {
        if ($_.FullyQualifiedErrorId -notmatch 'NoMatchingEventsFound') { $problems.Add("Wake history: $($_.Exception.Message)") }
    }

    $tasks = @()
    try {
        $tasks = @(Get-ScheduledTask -ErrorAction Stop |
            Where-Object { $_.Settings.WakeToRun -and $_.State -ne 'Disabled' } |
            ForEach-Object { [pscustomobject]@{ Path = $_.TaskPath; Name = $_.TaskName } })
    } catch { $problems.Add("Scheduled tasks: $($_.Exception.Message)") }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $requests = @()
    if ($isAdmin) {
        $text = powercfg.exe /requests
        if ($LASTEXITCODE -eq 0) { $requests = @(ConvertFrom-PowerRequest $text) } else { $problems.Add('Sleep blockers: powercfg /requests failed.') }
    }

    # Event 506 is only written by PCs that use Modern Standby.
    $modern = $null -ne (Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 506 } -MaxEvents 1 -ErrorAction SilentlyContinue)

    [pscustomobject]@{
        Version = $WhyAwakeVersion
        IsAdmin = $isAdmin
        ModernStandby = $modern
        Wakes = $wakes
        WakeTasks = $tasks
        WakeDevices = @(powercfg.exe /devicequery wake_armed | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() })
        WakeTimers = ConvertFrom-PowerSetting (powercfg.exe /query SCHEME_CURRENT SUB_SLEEP RTCWAKE)
        SleepAfterSeconds = ConvertFrom-PowerSetting (powercfg.exe /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE)
        SleepBlockers = $requests
        HasBattery = $null -ne (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
        Problems = $problems.ToArray()
    }
}

function Format-Minutes([double]$Minutes) {
    if ($Minutes -lt 60) { return "$Minutes min" }
    '{0} h {1} min' -f [math]::Floor($Minutes / 60), ($Minutes % 60)
}

function Show-WakeReport {
    param($Report)
    function Title($Text) { Write-Host "`n$Text" -ForegroundColor Cyan }
    function Fix($Text) { Write-Host "    fix: $Text" -ForegroundColor Green }

    Title 'WHY DID IT WAKE UP?'
    if (-not $Report.Wakes) { Write-Host '  No wake-ups in the event log.' }
    foreach ($wake in $Report.Wakes) {
        Write-Host ('  {0:yyyy-MM-dd HH:mm}  after {1} of {2}' -f $wake.Woke, (Format-Minutes $wake.Minutes), $wake.State)
        Write-Host "    $($wake.Cause): $($wake.Detail)" -ForegroundColor $(if ($wake.Cause -eq 'Unknown') { 'DarkGray' } else { 'Yellow' })
    }
    if ($Report.ModernStandby) { Write-Host '  This PC uses Modern Standby. For a full history run: powercfg /sleepstudy' }

    Title 'WHAT IS ALLOWED TO WAKE IT?'
    foreach ($task in $Report.WakeTasks) {
        Write-Host "  Task    $($task.Path)$($task.Name)"
        $quote = { param($s) "'" + $s.Replace("'", "''") + "'" }
        Fix "`$t = Get-ScheduledTask -TaskPath $(& $quote $task.Path) -TaskName $(& $quote $task.Name); `$t.Settings.WakeToRun = `$false; `$t | Set-ScheduledTask"
    }
    foreach ($device in $Report.WakeDevices) { Write-Host "  Device  $device" }
    if ($Report.WakeDevices) { Fix 'powercfg /devicedisablewake "<device name>"   (keep one keyboard, so you can still wake the PC)' }
    $timers = @{ 0 = 'off'; 1 = 'on'; 2 = 'important ones only' }
    if ($Report.WakeTimers) {
        Write-Host "  Timers  plugged in: $($timers[[int]$Report.WakeTimers.AC])$(if ($Report.HasBattery) { ", battery: $($timers[[int]$Report.WakeTimers.Battery])" })"
        if ($Report.WakeTimers.AC -ne 0) { Fix 'powercfg /setacvalueindex SCHEME_CURRENT SUB_SLEEP RTCWAKE 0; powercfg /setactive SCHEME_CURRENT' }
    }

    Title 'WHY DOES IT NOT GO TO SLEEP?'
    if ($Report.SleepAfterSeconds) {
        if ($Report.SleepAfterSeconds.AC -eq 0) {
            Write-Host '  Automatic sleep is turned off while plugged in.' -ForegroundColor Yellow
            Fix 'powercfg /change standby-timeout-ac 30'
        } else { Write-Host "  It should sleep after $(Format-Minutes ([math]::Round($Report.SleepAfterSeconds.AC / 60))) without input while plugged in." }
        if ($Report.HasBattery -and $Report.SleepAfterSeconds.Battery -eq 0) {
            Write-Host '  Automatic sleep is turned off on battery.' -ForegroundColor Yellow
            Fix 'powercfg /change standby-timeout-dc 15'
        }
    }
    if (-not $Report.IsAdmin) { Write-Host '  To see which app is blocking sleep right now, run this in a terminal opened as administrator.' }
    elseif (-not $Report.SleepBlockers) { Write-Host '  No app or driver is blocking sleep right now.' }
    foreach ($blocker in $Report.SleepBlockers) {
        Write-Host "  $(Format-Blocker $blocker)" -ForegroundColor Yellow
        if ($blocker.Type -eq 'PROCESS') { Fix "close it, or let Windows ignore it: powercfg /requestsoverride PROCESS `"$(Get-ShortName $blocker.Name)`" $($blocker.Blocks)" }
    }
    if ($Report.SleepBlockers | Where-Object Type -eq 'DRIVER') { Write-Host '  Audio drivers stop blocking when nothing plays sound any more.' }
    foreach ($problem in $Report.Problems) { Write-Host "  Could not check: $problem" -ForegroundColor Red }
    Write-Host "`nwhyawake $WhyAwakeVersion changed nothing. Fixes marked green are commands you can run yourself, as administrator.`n" -ForegroundColor DarkGray
}

# Dot-sourcing loads the functions only, which is what the tests do.
if ($MyInvocation.InvocationName -ne '.') {
    $report = Get-WakeReport -Last $Last
    if ($Json) { $report | ConvertTo-Json -Depth 4 } else { Show-WakeReport $report }
}
