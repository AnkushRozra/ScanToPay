<div align="center">

# ScanToPay

**Scan and pay by UPI on an iPhone whose main camera is broken.**

Reads the code through the lenses that still work,<br>
then hands the payment to Google Pay or CRED.

![iOS: 18+](https://img.shields.io/badge/iOS-18+-000000?style=flat-square&logo=apple&logoColor=white)
![Swift: 6](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)
![build: no Mac needed](https://img.shields.io/badge/build-no%20Mac%20needed-0c5a43?style=flat-square)
![license: MIT](https://img.shields.io/badge/license-MIT-blue?style=flat-square)

[Get started](#get-started) · [Using the app](#using-the-app) · [Privacy](#payments-and-privacy) · [Project page](https://ankushrozra.github.io/projects/upi-scan/)

</div>

## What ScanToPay does

When an iPhone's main camera fails, payment apps can no longer scan a UPI code. ScanToPay lets you choose another lens,
or a photo from your library, reads the code and opens your payment app with the details filled in.

It is a small SwiftUI app, written and built on Windows with [xtool](https://github.com/xtool-org/xtool) instead of a Mac.

## Features

- **Uses the working lenses.** You choose the lens, and the app checks that it is sending a picture and not a black frame.
- **Zooms by itself.** If no code is found, it steps through zoom levels every two seconds.
- **Reads saved photos.** A QR code in your photo library works too.
- **Shows who you are paying** before anything opens.
- **Brings back the flashlight** when the built-in one goes through the faulty camera.

## Get started

ScanToPay is not on the App Store. You build it and install it on your own iPhone.

### Requirements

- An iPhone with iOS 18 or newer, with Google Pay or CRED
- An Apple ID. A free one works
- [xtool](https://github.com/xtool-org/xtool), installed and set up with its
  [Linux and Windows guide](https://xtool.sh/documentation/xtooldocs/installation-linux) or
  [macOS guide](https://xtool.sh/documentation/xtooldocs/installation-macos)

### 1. Get the code

```bash
git clone https://github.com/AnkushRozra/ScanToPay.git
cd ScanToPay
```

Change `com.example.UPIScan` to an identifier of your own in both `xtool.yml` and `Info.plist`.

### 2. Build and install

**On macOS or Linux,** connect the iPhone and run:

```bash
xtool dev run
```

**On Windows,** xtool runs inside WSL, and the iPhone is reached through Apple's own service. Install the
*Apple Devices* app (or iTunes) and set up xtool in an Ubuntu 24.04 WSL distribution. Then:

```powershell
.\scripts\wsl-iphone-relay.ps1    # once, in PowerShell as Administrator
.\scripts\xtool-dev.ps1           # build, install and open
```

The first script adds a port forward and a firewall rule limited to the WSL network. Run it again if the WSL address
changes, which can happen after a restart.

### 3. Allow the app on the iPhone

If the iPhone asks, turn on **Settings → Privacy & Security → Developer Mode** and trust your Apple ID under
**Settings → General → VPN & Device Management**.

### 4. Keep it installed

Apps signed with a free Apple ID stop opening after seven days. On Windows, `scripts\auto-reinstall.ps1` reinstalls the
app once the last install is five days old. Run it a few times a day with Windows Task Scheduler.

## Using the app

1. Point the camera at a UPI code, or tap **Photo** to pick a picture.
2. If the picture is black, choose another lens.
3. Check the name and UPI ID, then add an amount if the code doesn't have one.
4. Tap **Google Pay** or **CRED**, and enter your PIN there.

For the flashlight, make a Shortcut that opens `upiscan://flashlight`.

> [!NOTE]
> Google Pay declines personal payments that come from other apps. For those, ScanToPay copies the UPI ID and opens
> Google Pay, where you paste it.

## Payments and privacy

- The text of the code is passed on exactly as scanned. An amount is added only if the code had none.
- Your PIN is only ever entered in the payment app.
- ScanToPay makes no network requests and saves nothing.

## How it works

```mermaid
flowchart LR
  A[Camera or photo] --> B[Read the QR code] --> C[Show who is being paid] --> D[Open Google Pay or CRED] --> E[Enter the PIN there]
```

| File in `Sources/UPIScan` | Purpose |
|---|---|
| `CameraScanner.swift` | Lenses, zoom steps and the black picture check |
| `UPIPayment.swift` | Reads the UPI link and keeps its original text |
| `UPIApp.swift` | The payment apps and their link formats |
| `ScannerView.swift`, `PaymentSheet.swift` | The two main screens |
| `FlashlightView.swift` | The flashlight |

## Troubleshooting

| Problem | Try this |
|---|---|
| The iPhone is not found on Windows | Unlock it, plug it in, open Apple Devices and tap **Trust** |
| "Relay is not listening" | Run `wsl-iphone-relay.ps1` again as Administrator |
| The app stopped opening | The seven days are over. Install it again |
| The payment app didn't open | Check that it is installed, or copy the UPI ID and pay from the app |

## Contributing

Bug reports and ideas are welcome: [open an issue](https://github.com/AnkushRozra/ScanToPay/issues) or send a pull request.
Good places to start:

- Other payment apps, in `UPIApp.swift`
- Screenshots from different iPhones

## License

[MIT](LICENSE). Not affiliated with NPCI, Google Pay or CRED.
