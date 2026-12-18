# The core in Swift

Mac screen → DJI Goggles 3, with head tracking and the checked stop, without Python. **Not tried on goggles yet.** Until it
is, the Python in `orchestrator/` and `eyepiece-pc/` is what the programs run, and its rules are the ones that count.

| Library | What it does | Ported from |
|---|---|---|
| `GogglesProtocol` | DUML packets, the receiver's protocol, models, clock and Stop | `goggles_usb.py`, `device_profiles.py`, `eyepiece_pc.py` |
| `GogglesUSB` | chooses the goggles, asks who they are, switches service mode on | `goggles_usb.py` |
| `GogglesDeploy` | adb, the receiver's installation, its safety checks and the checked stop | `deploy_goggles3.py`, `tg_coexist.py` |
| `GogglesStream` | keeps the picture going: late pictures, heat, still pictures, lost connections | `eyepiece_pc.py` |
| `GogglesSession` | one whole run, reported as typed events | `service_mode.py`, `deadman.py`, `gl_session.py` |

Everything that reaches the goggles is here, in three files: `MacUSB.swift`, `Adb.swift` and `ReceiverLink.swift`
(`tests/test_swift_core_golden.py` checks that). It has only been built on a Mac; another system needs its own `USBBus` and
`PictureSource`. The Mac's picture comes from `mac-app/app/Sources/GogglesEngine`.

## Tests

```bash
cd swift-core && swift test                       # no goggles, no adb
python3 -m pytest tests/test_swift_core_golden.py # from the repository's folder
```

`tests/swift_core/golden_*.py` run the Python on simulated goggles and record every command and answer, also with a Stop or a lost
cable at each step. The Swift has to do the same, step by step. The second command fails when the Python has changed since:
run the script it names, then make the Swift follow.

## Different from the Python on purpose

- A Stop cannot cut short the checked stop at the end of an uninstall.
- The bitrate chosen in the Mac app is used (at most 60 Mbit/s); the Python replaces it with its own plan.
- When a late picture breaks the chain, the encoder is asked for a key picture at once.

## Not here

360° video, analog, Goggles 2, Integra and N3, Windows, and the x264 encoder. Where the analog is installed on the goggles,
or might be, nothing is written to them.
