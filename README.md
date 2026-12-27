# ScanToPay

**An iPhone payment scanner for a phone whose main camera is broken, built on Windows without a Mac.**

When an iPhone's main camera fails, scanning a UPI code to pay becomes a problem. This app reads the code through the
lenses that still work and hands the payment to Google Pay or CRED. More on the [project page](https://ankushrozra.github.io/projects/upi-scan/).

## What it does

- **Uses the working lenses.** You choose the lens, and the app checks that it is sending a picture and not a black frame.
- **Zooms by itself.** If no code is found, it steps through zoom levels every two seconds.
- **Reads saved photos.** A QR code in the photo library works too.
- **Brings back the flashlight** when the built-in one goes through the faulty camera. A Shortcut can open `upiscan://flashlight`.
- **Shows who you are paying** before anything opens.

## Payments and privacy

- The text of the QR code is passed on exactly as scanned. An amount is added only if the code had none.
- The PIN is only ever entered in the payment app.
- The app makes no network requests and saves nothing.
- Google Pay declines personal payments opened from other apps, so for those the app copies the UPI ID and opens Google Pay for you to paste it.

## Build

You need iOS 18 or newer, an Apple ID (a free one works) and [xtool](https://github.com/xtool-org/xtool). On a Mac, or in Linux:

```bash
xtool dev build     # build only
xtool dev run       # build, install and open on a connected iPhone
```

Change `com.example.UPIScan` in `xtool.yml` and `Info.plist` to an identifier of your own.

### From Windows, through WSL

The scripts expect xtool inside an Ubuntu 24.04 WSL distribution, and Apple's *Apple Devices* app (or iTunes) on Windows.

```powershell
.\scripts\wsl-iphone-relay.ps1    # as Administrator: lets WSL reach the iPhone through Windows
.\scripts\xtool-dev.ps1           # build, install and open
.\scripts\xtool-dev.ps1 build     # build only
```

`wsl-iphone-relay.ps1` adds a port forward and a firewall rule limited to the WSL network. Run it again if the WSL address changes.

Free Apple signing expires after seven days. `scripts\auto-reinstall.ps1` reinstalls the app once the last install is
five days old; run it a few times a day from Windows Task Scheduler.

## Limits

A personal app, not on the App Store. Only Google Pay and CRED are offered; add others in `Sources/UPIScan/UPIApp.swift`.

## License

[MIT](LICENSE). Not affiliated with NPCI, Google Pay or CRED.
