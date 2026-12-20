# Credits for reused code

This file records third-party code reused (copied or ported) into this repository, so the
authorship is visible next to the files that reuse it. Licenses and pinned commits are in
[THIRD_PARTY.md](THIRD_PARTY.md) and [NOTICE](NOTICE); the community (code and help) is in
[CONTRIBUTORS.md](CONTRIBUTORS.md).

## DJI Goggles N3 PC-screen path

- **nitinbngowda / OpenN3Display** — <https://github.com/nitinbngowda/OpenN3Display> —
  GPL-3.0-or-later (commit `38f6c0d`, v0.4.2). This is the user-confirmed project for showing a
  PC screen on the DJI Goggles N3 over the stock RNDIS USB link (TCP 5572, no `sys.usb.config`
  change), on firmware `01.00.0900`.
  - `orchestrator/n3_video0.py` ports OpenN3Display `src/openn3display/streamer.py`: the H.264
    Annex-B access-unit helpers (`AUD`, `analyze_au`, `split_aus`), the `[u32 LE length][AU]` wire
    framing, the low-latency FFmpeg command line (`build_ffmpeg_cmd`), and the capture -> frame ->
    send loop. The device steps (push the receiver, stop/restore the DJI screen, launch the
    receiver) follow OpenN3Display `src/openn3display/device.py`, issued over this branch's
    stock-RNDIS root command channel instead of `adb shell` (bug B-063: the USB composition is
    never changed).
  - `goggles-mods/dist-n3-video0/n3_video0_rx` is OpenN3Display's prebuilt standalone receiver
    (`device/prebuilt/n3_video0_rx`, SHA-256 `ae4ce595…49eb`), shipped unmodified. We rebuilt it
    from source byte for byte (NDK r26b, `goggles-mods/dist-n3-video0/build.sh`). Corresponding
    source for this GPL binary sits next to it in `goggles-mods/dist-n3-video0/src/`
    (OpenN3Display `device/video0-rx/n3_video0_rx.c` and `v0_link.h` at the pinned commit). It runs from `/data/local/tmp/odji/` with zero `/vendor` or
    `/system` writes and nothing starts it at boot.
