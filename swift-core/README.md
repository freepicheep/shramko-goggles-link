# The core in Swift

Screen → DJI Goggles 3, with head tracking and the checked stop, without Python. The Mac app runs it; on Windows the program in
[windows-app](../windows-app/README.md) does, which has not run on goggles yet. The released Windows and Linux programs run the
Python in `orchestrator/` and `eyepiece-pc/`, and its rules are the ones that count.

| Library | What it does | Ported from |
|---|---|---|
| `GogglesProtocol` | DUML packets, the receiver's protocol, models, clock and Stop | `goggles_usb.py`, `device_profiles.py`, `eyepiece_pc.py` |
| `GogglesUSB` | chooses the goggles, asks who they are, switches service mode on; Windows' drivers | `goggles_usb.py`, `winpnp.py` |
| `GogglesDeploy` | adb, the receiver's installation, its safety checks and the checked stop | `deploy_goggles3.py`, `tg_coexist.py` |
| `GogglesStream` | keeps the picture going: late pictures, heat, still pictures, lost connections | `eyepiece_pc.py` |
| `GogglesView` | where the head looks and what it sees there: 360° films, a screen fixed in space | `vr360/`, `world_screen.py` |
| `GogglesAnalog` | Analog FPV channel, package store, runner, coexist rules, shared lock and panel state machine | `gui/analog*.py`, `tg_coexist.py` |
| `GogglesSession` | one whole run, reported as typed events | `service_mode.py`, `deadman.py`, `gl_session.py` |

Everything that reaches the goggles is here: USB in `MacUSB.swift` and `WindowsUSB.swift` (with `CWindowsUSB.c` under it, and
`LibUSB0.swift` for the driver of DJI Assistant 2), `Adb.swift`, `ChildProcess.swift` (which runs checked analog packages),
and `ReceiverLink.swift` with its sockets in `Connection.swift` (`tests/test_swift_core_golden.py` checks that). A system brings its
own `USBBus` and `PictureSource`. The Mac's picture comes from `mac-app/app/Sources/GogglesEngine`, the one on Windows from
`windows-native/`.

## Tests

```bash
cd swift-core && swift test                       # no goggles, no adb
python3 -m pytest tests/test_swift_core_golden.py # from the repository's folder
```

`tests/swift_core/golden_*.py` run the Python on simulated goggles and record every command and answer, also with a Stop or a lost
cable at each step. The Swift has to do the same, step by step. The second command fails when the Python has changed since:
run the script it names, then make the Swift follow.

## Checked on real goggles

One session of 23 minutes, 2026-12-19: Goggles 3, firmware 01.00.1400, a MacBook Pro with Apple silicon, macOS 27.2.

| What | Result |
|---|---|
| Goggles found, service mode, adb | yes; from Connect to adb 8 s |
| Installation, `/vendor` read-only again | yes; from adb to the receiver listening 20 s |
| SELinux address | found by the search, the same as in the table for this firmware (`getprop` names no version here) |
| Picture of a whole screen | 100 fps sent and shown; 1 to 30 Mbit/s |
| Head pose from the goggles | about 100 samples a second arrive; not checked in a simulator |
| macOS Game Mode (a simulator in full screen) | picture down to 0 fps for seconds, then 40 to 50 fps; back to 100 fps with Game Mode off |
| Step down to 50 fps, and up again | yes |
| Capture that gives no pictures | started again after 5 s, with a new connection to the receiver |
| Stop | 5.7 s; stock `dji_glasses` runs, SELinux reads enforcing |

**Not checked yet:** the cable pulled, the app killed, the Mac asleep, uninstall, a single window, the test picture, other
firmware, Intel Macs.

## Different from the Python on purpose

- A Stop cannot cut short the checked stop at the end of an uninstall.
- The bitrate chosen in the Mac app is used (at most 60 Mbit/s); the Python replaces it with its own plan.
- A screen fixed in space uses the steadier prediction of the 360° player, and has no place of its own besides size and curve.
- When a late picture breaks the chain, the encoder is asked for a key picture at once.

## Not here

- 360° films, 360° websites and the screen fixed in space are on the Mac only; none has been seen in goggles yet.
- Of the websites: the simulated mouse for other sites' players, fisheye films on DeoVR, and the measured delay (the Mac uses an estimate).
- Analog on goggles: `GogglesAnalog` is wired into the Mac SwiftUI app, `goggles-link` CLI, and the Windows SwiftCrossUI window; what runs on the goggles is still the signed downloaded `analog_cli.py` package, and none of the Swift analog flows has been live-verified on physical goggles yet.
- Goggles 2 and Integra: nobody here has them, and their packets must not go out untested. The Python does them.
- N3, Linux, and the x264 encoder (the Mac and Windows encode on the graphics card).

Where the analog is installed on the goggles,
or might be, nothing is written to them.
