# Re-signs and reinstalls the app before their 7-day free signature expires.
# Run by the "xtool auto-reinstall" scheduled task several times a day; it only
# installs an app when its last successful install is 5+ days old, so a missed
# run (PC off, phone away) is caught up at the next one.
# Usage: .\auto-reinstall.ps1 [-Days 5] [-Tries 10] [-Force]
param(
    [double]$Days = 5,
    [int]$Tries = 10,
    [switch]$Force
)
$root = $PSScriptRoot
$Apps = @('UPIScan')
$logDir = Join-Path $root 'logs'
New-Item -ItemType Directory -Force $logDir | Out-Null
$log = Join-Path $logDir 'auto-reinstall.log'
function Write-Log($msg) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg" | Tee-Object -FilePath $log -Append }

# Is the iPhone visible (Wi-Fi or cable) to Apple's device service?
function Test-Phone {
    $plist = '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>MessageType</key><string>ListDevices</string><key>ClientVersionString</key><string>auto-reinstall</string><key>ProgName</key><string>auto-reinstall</string></dict></plist>'
    $body = [Text.Encoding]::UTF8.GetBytes($plist)
    $hdr = New-Object byte[] 16
    [BitConverter]::GetBytes([uint32](16 + $body.Length)).CopyTo($hdr, 0)
    [BitConverter]::GetBytes([uint32]1).CopyTo($hdr, 4)
    [BitConverter]::GetBytes([uint32]8).CopyTo($hdr, 8)
    [BitConverter]::GetBytes([uint32]1).CopyTo($hdr, 12)
    try {
        $c = New-Object Net.Sockets.TcpClient('127.0.0.1', 27015)
        $s = $c.GetStream(); $s.ReadTimeout = 5000
        $s.Write($hdr, 0, 16); $s.Write($body, 0, $body.Length)
        $rh = New-Object byte[] 16; $n = 0
        while ($n -lt 16) { $r = $s.Read($rh, $n, 16 - $n); if ($r -le 0) { return $null }; $n += $r }
        $len = [BitConverter]::ToUInt32($rh, 0) - 16
        $rb = New-Object byte[] $len; $n = 0
        while ($n -lt $len) { $r = $s.Read($rb, $n, $len - $n); if ($r -le 0) { return $null }; $n += $r }
        $c.Close()
        $m = [regex]::Match([Text.Encoding]::UTF8.GetString($rb), '<key>ConnectionType</key>\s*<string>([^<]+)</string>')
        if ($m.Success) { return $m.Groups[1].Value } else { return $null }
    } catch { return $null }
}

# Windows notification (shown as coming from Windows PowerShell).
function Show-Toast([string]$title, [string]$text) {
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $esc = { param($s) [Security.SecurityElement]::Escape($s) }
        $xml.LoadXml("<toast scenario='reminder'><visual><binding template='ToastGeneric'><text>$(& $esc $title)</text><text>$(& $esc $text)</text></binding></visual><actions><action content='OK' arguments='ok' activationType='system'/></actions></toast>")
        $aumid = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($aumid).Show([Windows.UI.Notifications.ToastNotification]::new($xml))
    } catch { Write-Log "  (could not show notification: $($_.Exception.Message))" }
}

$due = foreach ($app in $Apps) {
    $stamp = Join-Path $logDir "last-install-$app.txt"
    $last = if (Test-Path $stamp) { [datetime](Get-Content $stamp -Raw).Trim() } else { [datetime]::MinValue }
    if ($Force -or ((Get-Date) - $last).TotalDays -ge $Days) { $app }
}
if (-not $due) { exit 0 }   # nothing due: stay quiet
# Office hours (9 AM–6 PM): don't try, even when triggered by a sign-in.
$h = (Get-Date).Hour
if (-not $Force -and $h -ge 9 -and $h -lt 18) { exit 0 }

# (Re)start Apple's device service. After the iPhone has been locked and unlocked it
# often stays missing from the service's list until the service restarts.
function Restart-DeviceService {
    Get-Process AppleMobileDeviceProcess -ErrorAction SilentlyContinue | Stop-Process -Force -Confirm:$false
    Start-Sleep 3
    $dev = Get-AppxPackage AppleInc.AppleDevices
    if ($dev) { Invoke-CommandInDesktopPackage -PackageFamilyName $dev.PackageFamilyName -AppId 'App' -Command "$($dev.InstallLocation)\AppleMobileDeviceLauncher.exe" }
    Start-Sleep 15
}

if (-not (Get-Process AppleMobileDeviceProcess -ErrorAction SilentlyContinue)) { Restart-DeviceService } else { Start-Sleep 5 }
$conn = Test-Phone
if (-not $conn) { Restart-DeviceService; $conn = Test-Phone }
if (-not $conn) {
    # A locked iPhone drops off Wi-Fi, so ask the user to unlock it and wait up to 15 minutes,
    # restarting the device service every 2 minutes so it notices the phone once it's back.
    Show-Toast 'Unlock your iPhone' "$($due -join ', ') needs its weekly refresh. Unlock the iPhone (on home Wi-Fi) within 15 minutes."
    for ($i = 1; $i -le 90 -and -not $conn; $i++) {
        Start-Sleep 10
        $conn = Test-Phone
        if (-not $conn -and $i % 12 -eq 0) { Restart-DeviceService; $conn = Test-Phone }
    }
}
if (-not $conn) { Write-Log "Due: $($due -join ', '). iPhone not found on Wi-Fi or cable; will retry at the next run."; exit 1 }

$failed = $false
foreach ($app in $due) {
    Write-Log "Reinstalling $app over $conn..."
    $ok = $false
    for ($try = 1; $try -le $Tries -and -not $ok; $try++) {
        $out = & (Join-Path $root 'xtool-dev.ps1') 2>&1 | ForEach-Object { "$_" }
        if ($out -match '\[Verifying\] 100%') {
            $ok = $true
            (Get-Date).ToString('o') | Set-Content (Join-Path $logDir "last-install-$app.txt")
            $until = (Get-Date).AddDays(7).ToString('ddd d MMM HH:mm')
            Write-Log "$app installed (try $try). Valid until about $until."
            Show-Toast "$app refreshed" "Valid until about $until. You can lock your iPhone."
        } else {
            $err = ($out | Where-Object { $_ -match 'Error' } | Select-Object -Last 1)
            if (-not $err) { $err = ($out | Select-Object -Last 1) }
            Write-Log "  try ${try} failed: $("$err".Substring(0, [math]::Min(200, "$err".Length)))"
            if ($try -lt $Tries) {
                Start-Sleep ([math]::Min(60 * $try, 300))   # 1, 2, 3, 4, then 5 min between tries
                if (-not (Test-Phone)) {
                    # Phone dropped out (locked, or the device service lost it): restart and wait up to 3 min.
                    Restart-DeviceService
                    for ($w = 0; $w -lt 18 -and -not (Test-Phone); $w++) { Start-Sleep 10 }
                }
            }
        }
    }
    if (-not $ok) { $failed = $true; Write-Log "$app NOT installed; will retry at the next run." }
}
if ($failed) { exit 1 } else { exit 0 }
