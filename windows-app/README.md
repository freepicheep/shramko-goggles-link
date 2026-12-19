# The Windows program in Swift

`goggles-link.exe` shows a Windows PC's screen in DJI Goggles 3, with head tracking and the checked stop, without Python and
ffmpeg. `goggles-link-window.exe` is a window for it. The released Windows app is still the Python one.

**Not live-verified:** nobody has run either with goggles yet, and they have not been built on Windows yet.

```powershell
goggles-link detect                # which goggles are connected; changes nothing
goggles-link run                   # Ctrl+C stops; wait until the goggles are back on their own screen
goggles-link screens               # which number each screen has
goggles-link run --output 1 --fps 50 --mbit 20 --pose-port 4242
goggles-link uninstall             # take the receiver off the goggles
goggles-link restore-usb           # give the goggles' USB link back to DJI Assistant 2, when it does not see them
```

It uses [swift-core](../swift-core/README.md) for everything on the goggles and
[sgl-capture-win.exe](../windows-native/README.md) for the picture. Each `run` and `uninstall` is also written to
`%LOCALAPPDATA%\ShramkoGogglesLink\logs\goggles-link-swift.log`.

## The window

`goggles-link-window.exe` starts the `goggles-link.exe` next to it, with `--events`: what happens comes back as JSON lines
(`EventLine` in swift-core, the same words as the Mac app's), and the end of its stdin is the stop. So the goggles are also set back
when the window crashes. What the window knows and does is in `Sources/WindowLogic`, its looks are in `ui/`, written with
[SwiftCrossUI](https://github.com/moreSwift/swift-cross-ui). `ui/` is a package of its own, so `goggles-link` builds without it.

## What it needs

- A **USB driver** for the goggles' link: Windows' own WinUSB, or the one DJI Assistant 2 installs (libusb0). When there is none, the
  program sets WinUSB up. That needs administrator rights once, so Windows asks. `restore-usb` undoes it.
- **DJI Assistant 2 closed.** While it runs nothing is sent to the goggles: it may be updating their firmware, and an update that is
  cut off can leave them unusable. This program never closes it by itself.
- **adb.exe** next to the program, on `PATH`, or named by `SHRAMKO_ADB`.
- **sgl-capture-win.exe** next to the program, in `windows-native/` of the checkout, or named by `SHRAMKO_NATIVE_HELPER`.
- **goggles-mods/dist** next to the program or in the checkout.

## Build

Swift 6 for Windows from [swift.org](https://www.swift.org/install/windows/), with the Visual Studio parts it names. SwiftPM downloads
[swift-crypto](https://github.com/apple/swift-crypto) for the checksums.

```powershell
powershell -ExecutionPolicy Bypass -File windows-native\build.ps1
cd windows-app; swift test; swift build -c release
swift build --package-path ui -c release      # the window
```

`swift test` also runs on a Mac, with shell scripts in place of the other programs. The window opens there too:
`GL_ENGINE=<a stand-in for goggles-link> swift run --package-path ui`.

## Not here yet

- Goggles 3 that Windows lists under the Integra's name: they are refused. The released app asks them who they are.
- A picture that says why the stream is paused (goggles too hot, battery low): the picture stops without it, and the window says why.
- In the window: other languages than English, the pages of the released app (reports, updates, community).
- Dimming a picture that stands still, zoom, one window instead of the screen, 360° video, analog, Goggles 2 and Integra.

## Closing the window

Ctrl+C is the checked stop. When the console window is closed, or Windows shuts down, the program asks the watchdog on the goggles to do the
stop; if that does not get through, the watchdog does it by itself after about 20 s.

`goggles-link-window.exe` cannot be closed while a run is on: press Stop first.
