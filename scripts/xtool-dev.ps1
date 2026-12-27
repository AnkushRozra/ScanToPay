# Build and install the app on the iPhone from Windows.
# Usage:  .\scripts\xtool-dev.ps1            (build + install + run)
#         .\scripts\xtool-dev.ps1 build      (build only)
# The iPhone talks to WSL through iTunes' Apple Mobile Device service
# (relayed on <WSL host IP>:27015 by wsl-iphone-relay.ps1), not usbipd.
param(
    [ValidateSet('run', 'build')] [string]$Action = 'run',
    [string]$Distro = 'Ubuntu-24.04'
)
$ErrorActionPreference = 'Stop'

if ($Action -ne 'build') {
    # 1. Make sure Apple's Mobile Device process is running (Apple Devices app, else iTunes).
    if (-not (Get-Process AppleMobileDeviceProcess -ErrorAction SilentlyContinue)) {
        Write-Host 'Starting Apple Mobile Device process...'
        $dev = Get-AppxPackage AppleInc.AppleDevices
        if ($dev) {
            Invoke-CommandInDesktopPackage -PackageFamilyName $dev.PackageFamilyName -AppId 'App' -Command "$($dev.InstallLocation)\AppleMobileDeviceLauncher.exe"
        } else {
            $it = Get-AppxPackage AppleInc.iTunes
            Invoke-CommandInDesktopPackage -PackageFamilyName $it.PackageFamilyName -AppId 'iTunes' -Command "$($it.InstallLocation)\iTunesMobileDeviceLauncher.exe"
        }
        Start-Sleep 20
        Write-Host 'If the phone is not found: keep it unlocked on Wi-Fi, or plug it in.'
    }

    # 2. Check the relay still matches the WSL host address (it can change after a reboot).
    $wslHost = (Get-NetIPAddress -InterfaceAlias 'vEthernet (WSL*' -AddressFamily IPv4).IPAddress | Select-Object -First 1
    $proxy = netsh interface portproxy show v4tov4 | Select-String "$wslHost\s+27015"
    if (-not $proxy) {
        Write-Warning "Relay is not listening on ${wslHost}:27015. Run wsl-iphone-relay.ps1 as Administrator."
        exit 1
    }
} else {
    $wslHost = '127.0.0.1'
}

# 3. Build / install from WSL.
$sub = if ($Action -eq 'build') { 'dev build' } else { 'dev run' }
# Compiler warnings go to stderr; don't let Windows PowerShell treat them as failures.
$ErrorActionPreference = 'Continue'
wsl -d $Distro --cd (Split-Path $PSScriptRoot) -- bash -lc "export USBMUXD_SOCKET_ADDRESS=${wslHost}:27015; xtool $sub"
