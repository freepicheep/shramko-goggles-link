# Goggles → PC from tinkerglass' Screen Cast (receive source "Goggles screen")

Code: `gui/recv/screencast.py` (`ScreencastSource`, wire format), `gui/recv/api.py` (`sources`, `start({'source'})`),
tab `gui/ui/shell.html` (`#rx-source-row`), tests `tests/test_recv_screencast.py`. Upstream read at
tinkerglass-org/tinkerglass `8a21dc90` (merge of PR #190, which touches the USB mode and `mods/screencast/web`);
Screen Cast is by rodrigoniebla-cyber, AGPL-3.0-or-later. Only the format was read; no code is copied (THIRD_PARTY.md).

## What the format is (from `mods/screencast/bridge/bridge.h`, `web/wire.ts`, `web/cast.ts`, README)

- Records on the USB video interface (the one PC Display uses the other way; one program at a time, `run/video.lock`):
  u32 big-endian length, a 4-byte ASCII tag, the body; integers big-endian; at most 16 MiB
  (`limits.screencast_record_max`). Version 5.
- PC → goggles: `HELO` u32 version, nonce, pixfmt (0 or 1 = H.264 liveview, 2 = NV12 drone camera), scale, fps
  (both 0 for the liveview); `PING` u64 pc_us; `QUIT` (only after the INFO, else it ends the next PC's cast).
- Goggles → PC: `INFO` version, nonce (echo), w, h, fps, pixfmt; `FRAM` u64 pts_us, u32 seq, one Annex-B access unit
  (the first is an IDR with SPS/PPS; after a drop the bridge resumes at an IDR); `PONG` pc_us, device_us; `STAT` once
  a second (u64 device_us + 11 u32: interval, in, sent, dropped, queue, bytes, min/max frame, keys, lag, write max);
  `DONE` reason text. INFO then DONE is a refusal (protocol, another PC casting, liveview library missing).
- Stale bytes of an earlier session are skipped: the PC looks for the 16-byte start of the INFO with its nonce.
- Start (web/cast.ts): claim the video interface first, then `Launch{entry: "screencast", replace: true}` on the control
  link, then PING + HELO; INFO within 5 s, first FRAM within 4 s ("no frame within 4 s"), PING every 1 s, 4 s without
  a byte = the bridge is gone. The bridge serves one PC and exits when it leaves (QUIT, or the interface closes), or
  when no HELO comes within 30 s.
- Launch codes (core/link/link.c): unknown entry = `NOT_INSTALLED`; `FAILED` "exited during its start" with the reason
  in `run/screencast/bridge.log` (e.g. "the USB video interface is in use by pcdisplay ...: close it first").

## What this program does

Same transport modules as PC Display (`tg_usb.open_interface(PROTO_VIDEO)`, `goggles_link.control()`, `tg_wire.launch_frame`).
Differences from upstream: the Launch goes on control 1 with role PC app (this program's convention, as for PC Display),
upstream's CLI uses control 0; `restart()` sends nothing (the bridge resumes at an IDR itself). Messages:
`rx_msg_tg_no_goggles` (waits), `tg_not_installed`, `tg_busy` (local claim refused, or the bridge's log / DONE says
"in use by"), `tg_no_frames`, `tg_ended` (DONE with the reason); others are `rx_msg_error` with the reason as detail.
`TG_PIPE_TCP=127.0.0.1:<port>` reads a bridge on this PC without a launch (host tests).
Record writes this stream byte for byte (it starts at an IDR); only a stream with no IDR in its first written unit
gets one recovery point SEI (DJI's service-mode share, RECEIVER-DESIGN.md "Recording such a stream"), and the .h264
stays whenever the MP4 is under half its size.

## Not verified on real goggles (no goggles were touched for this change)

- That the liveview channel gives frames with no drone linked, and that menus and file playback are in it (the
  author reports frames without a drone; not measured here).
- The real launch over control 1 (PC Display's launch over control 1 is the only precedent), the real refusal codes
  and log line, the real STAT counters, the busy text on Windows (WinUSB claim of an interface PC Display holds).
- Preview and Record with the real 1920x1080 stream (the test stream is testsrc, 60 access units, 65 KB).
- The source picker in the real pywebview window (checked only as markup; the headless browser tests of the tab are
  the lead's run).
