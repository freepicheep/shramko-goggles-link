<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Icon of the Mac app">
</p>

<h1 align="center">Shramko Goggles Link for Mac</h1>

<p align="center">
  Your Mac's screen inside the <b>DJI Goggles 3</b>, over the USB-C cable.<br>
  The Mac app by <a href="https://github.com/swissgenfpv/goggles-link-mac">swissgenfpv</a>, with the core of this repository.
</p>

<p align="center">
  <a href="https://ko-fi.com/swissgenfpv"><img alt="Support me on Ko-fi" height="32" src="https://ko-fi.com/img/githubbutton_sm.svg"></a>
</p>

<p align="center">
  <img src="docs/screenshot-dark.png" width="520" alt="The main window (picture from the author's version 1.2.0)">
</p>

> **Unofficial.** Not made, tested or supported by DJI. It changes things inside the goggles, see
> [SECURITY.md](../SECURITY.md) of this repository. Use at your own risk, without warranty. Not for flying.

**State:** built and checked by our CI, without goggles. The author ran his version 1.2.0 (with our core 1.4.0) on
Goggles 3 with firmware 01.00.1600. The app with the Swift helper ran once on real goggles: Goggles 3 with firmware
01.00.1400 on an Apple silicon Mac, 2026-12-19, see [what was checked](../swift-core/README.md#checked-on-real-goggles).

## What it does

- One window and a menu bar item; start and stop with one click. English and German.
- A whole screen or a single window, up to 100 pictures a second, captured by the app's own helper `gl-engine`
  (ScreenCaptureKit and Apple's hardware encoder).
- A window that is minimised or hidden shows as black in the goggles, never as a frozen picture; the app says so.
- **360° films** (mp4, mov, m4v; equirectangular 360° or 180°): turn your head to look around. The sound plays on the Mac.
  While it runs: pause, 10 seconds back and forward, see more or less of it, and make the front where you look now.
- **Fixed in space:** the screen stays where it is while you turn your head (under the framing choice; size and curve under
  Advanced).
- **360° websites:** YouTube, DeoVR and the [FPV simulator](https://gsfpv.flyreelstudio.eu/en/) in a window of the app; its
  address bar leads anywhere else. Play a 360° film and it fills the window and turns with your head. Esc goes back to the
  page, R makes the front where you look. Leave the window uncovered: macOS stops drawing a page nobody can see. Films that
  DeoVR stores as fisheye, and other sites' players, are not turned. Google may refuse a sign-in in such a window. DeoVR
  addresses carry marks that say the visit comes from this app (`utm_source=shramko_goggles_link`), as in the Windows program.
- *These three follow the checked maths of the Python, but have not been seen in goggles yet.*
- The second tab, "Goggles → Mac", shows where that direction stands and which tasks wait for people with a Mac.
- Framing for screens that are not 16:9: all of it with bars, or a part that fills the goggles; zoom with a position.
- Nothing else to install: adb is inside, and nothing else is needed. It goes online only when
  you open the list of people, to load the newest one from GitHub (it has its own copy), or choose a 360° website.
- **Stop, or a lost connection, ends the session** and gives the goggles back; the next start installs the receiver anew.
- Log: `~/Library/Logs/Goggles Link/session.log`.

## Open it

macOS 14 or later (the ready-made app for Apple chips: macOS 15 or later), the DJI Goggles 3 and a USB-A to USB-C **data** cable,
with a USB-A adapter on Macs that only have USB-C. Through USB-C on both ends the goggles can take the Mac for a phone:
the Mac sees them while they are off and loses them as soon as they are on (seen on Goggles 3, 2026-12-19).

1. Unpack `ShramkoGogglesLink-macOS-app-<version>-<arch>.zip` (arm64 = Apple Silicon, x86_64 = Intel) and drag
   **Shramko Goggles Link** into **Applications**.
2. The app is signed ad hoc, not notarized by Apple, so macOS refuses the first start. Open **System Settings → Privacy &
   Security**, scroll to **Security** and click **Open Anyway**; the button is there for about an hour after the refused
   start ([Apple's description](https://support.apple.com/guide/mac-help/mh40616/mac)). *Not verified by us on a Mac.*
3. Quit DJI Assistant 2. Plug in the cable, **then** switch the goggles on.
4. Confirm the notes, allow **Screen Recording**, click **Connect**. The setup takes about 20 seconds; leave the goggles'
   buttons alone meanwhile. The source **Test picture** needs no permission and is good for a first try.
5. **Stop**, and wait 5–15 seconds until the goggles show the DJI view. When in doubt, switch them off and on again.

**Simulators: turn Game Mode off.** When a game fills the screen, macOS switches Game Mode on and gives every other program
the lowest priority, this app included: the picture stutters or stops for seconds (seen 2026-12-19). While the game is in
front, click the game controller in the menu bar and turn Game Mode off.

After an update macOS asks for Screen Recording again: an ad hoc signature is a new program to it. If the switch in System
Settings is on and the app still says it is not allowed, remove its entry there and add it again.

## Build

```bash
brew install --cask android-platform-tools
mac-app/scripts/build_app.sh          # -> mac-app/dist/Shramko Goggles Link.app
```

The app's helper is `gl-engine`, the Swift port of the core ([swift-core/](../swift-core/README.md)). The Python helper it
replaces is still here: `brew install libusb`, then `build_app.sh --python-engine` builds the same app with Python, pyusb,
ffmpeg and libusb inside.

Our CI (job `app` of [macos.yml](../.github/workflows/macos.yml)) uses the pinned ffmpeg and adb of
[packaging/macos](../packaging/macos/deps.lock) instead (`SHRAMKO_MAC_DEPS`) and checks the result with
`scripts/check_app.sh`.

```
app/         Swift package: GogglesLinkCore (pure logic), GogglesLink (the window), gl-capture (screen capture),
             GogglesEngine and gl-engine (the helper in Swift, see above)
backend/     Python helper: drives our core (orchestrator/, eyepiece-pc/), one JSON event per line to the window
scripts/     build_app.sh, check_app.sh, check_localization.sh, release.sh (needs a Developer ID)
```

The window never talks to the goggles itself: it starts the helper, and a stop is one SIGINT to it. The helper stops
cleanly by itself when the window is gone. Tests: `cd app && swift test`, `cd backend/tests && python3 -m unittest`, and
[tests/test_mac_app_contract.py](../tests/test_mac_app_contract.py), which fails when the app and the core stop fitting
together.

## Credits

The app is the work of **swissgenfpv** ([goggles-link-mac](https://github.com/swissgenfpv/goggles-link-mac)), imported
with its history; see [NOTICE](NOTICE). Earlier macOS groundwork: deanpayne-rgb, JF-Belanger and jonkers71. Licence:
[AGPL-3.0-or-later](LICENSE). Not affiliated with DJI; "DJI" and "DJI Goggles" are trademarks of their owner.
