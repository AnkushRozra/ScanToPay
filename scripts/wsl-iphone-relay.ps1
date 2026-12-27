# Run in an ELEVATED PowerShell (Run as Administrator).
# Lets xtool in WSL talk to your iPhone through Windows' Apple Mobile Device
# service (from iTunes) instead of usbipd, which fails with opTimeout.

$ErrorActionPreference = 'Stop'

# 1. Give the iPhone back to Windows (undo usbipd binding).
$apple = usbipd list | Select-String 'Apple Mobile Device' | Select-Object -First 1
if ($apple) {
    $busid = ($apple.ToString().Trim() -split '\s+')[0]
    if ($busid -match '^\d+-\d+$') {
        Write-Host "Unbinding iPhone at bus $busid from usbipd..."
        usbipd unbind --busid $busid
    }
}

# 2. Address of Windows as seen from WSL (vEthernet WSL adapter).
$wslHost = (Get-NetIPAddress -InterfaceAlias 'vEthernet (WSL*' -AddressFamily IPv4).IPAddress | Select-Object -First 1
Write-Host "WSL host address: $wslHost"

# 3. Allow only the WSL subnet to reach port 27015. Scoped by address, not by
#    adapter, because Windows recreates the WSL adapter on every reboot.
$prefix = (Get-NetIPAddress -IPAddress $wslHost).PrefixLength
$ip = [Net.IPAddress]::Parse($wslHost).GetAddressBytes()
$maskBits = [uint32]([math]::Pow(2, 32) - [math]::Pow(2, 32 - $prefix))
$ipNum = [uint32](([uint32]$ip[0] -shl 24) -bor ([uint32]$ip[1] -shl 16) -bor ([uint32]$ip[2] -shl 8) -bor $ip[3])
$net = $ipNum -band $maskBits
$subnet = '{0}.{1}.{2}.{3}/{4}' -f (($net -shr 24) -band 255), (($net -shr 16) -band 255), (($net -shr 8) -band 255), ($net -band 255), $prefix
Get-NetFirewallRule -DisplayName 'WSL usbmuxd 27015' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName 'WSL usbmuxd 27015' -Direction Inbound -Protocol TCP -LocalPort 27015 `
    -LocalAddress $wslHost -RemoteAddress $subnet -Action Allow | Out-Null
Write-Host "Firewall: allowing $subnet -> ${wslHost}:27015"

# 4. Forward <wslHost>:27015 -> 127.0.0.1:27015 (Apple Mobile Device service).
netsh interface portproxy set v4tov4 listenaddress=$wslHost listenport=27015 connectaddress=127.0.0.1 connectport=27015
netsh interface portproxy show v4tov4

Write-Host "`nDone. Unplug and replug the iPhone, keep iTunes open, and tap Trust if asked."
