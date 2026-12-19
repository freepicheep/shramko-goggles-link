# The Windows program in Swift

`goggles-link.exe` shows a Windows PC's screen in DJI Goggles 3, with head tracking and the checked stop, without Python and
ffmpeg. A command-line program for now; the window comes later. The released Windows app is still the Python one.

**Not live-verified:** nobody has run it with goggles yet.

```powershell
goggles-link detect                # which goggles are connected; changes nothing
goggles-link run                   # Ctrl+C stops; wait until the goggles are back on their own screen
goggles-link run --output 1 --fps 50 --mbit 20 --pose-port 4242
goggles-link uninstall             # take the receiver off the goggles
```

It uses [swift-core](../swift-core/README.md) for everything on the goggles and
[sgl-capture-win.exe](../windows-native/README.md) for the picture.

## What it needs

- The **WinUSB driver** on the goggles' USB link. The released app installs it: start it once with the goggles connected. This
  program only says when it is missing.
- **adb.exe** next to the program, on `PATH`, or named by `SHRAMKO_ADB`.
- **sgl-capture-win.exe** next to the program, in `windows-native/` of the checkout, or named by `SHRAMKO_NATIVE_HELPER`.
- **goggles-mods/dist** next to the program or in the checkout.

## Build

Swift 6 for Windows from [swift.org](https://www.swift.org/install/windows/), with the Visual Studio parts it names. SwiftPM downloads
[swift-crypto](https://github.com/apple/swift-crypto) for the checksums.

```powershell
powershell -ExecutionPolicy Bypass -File windows-native\build.ps1
cd windows-app; swift test; swift build -c release
```

`swift test` also runs on a Mac, with a shell script in place of the capture helper.

## Not here yet

- DJI Assistant 2's own USB driver (libusb0), and the installation of WinUSB.
- A picture that says why the stream is paused (goggles too hot, battery low): the picture stops without it, and the window says why.
- Dimming a picture that stands still, zoom, one window instead of the screen, 360° video, analog, Goggles 2 and Integra.

## Closing the window

Ctrl+C is the checked stop. When the window is closed, or Windows shuts down, the program asks the watchdog on the goggles to do the
stop; if that does not get through, the watchdog does it by itself after about 20 s.
