# Goggles to device: the PC receiver, designed (Track A, R1)

Status: design notes, partly overtaken by code; first live runs 18.12 ("Measured 18.12" below). The R1
recorder is written: [tools/goggles-recv](../../tools/goggles-recv/README.md) (#251).
It takes the OTG path recommended in section 2, and goggle-3-liveview's source shows
that path is simpler than it is drawn here: plain UDP from `192.168.60.2:9003` with an
8-byte header, one request packet and one acknowledgement per video unit. There is no
LogicLink tunnel and no DUML registration on it. So sections 1, 3 and 4 describe the
**other** path, the phone role of third-eye: use them for that path, and use section 4
from `[video]` down for what R1 still lacks (preview, MKV/MP4, OBS).

This complements [PLAN.md](PLAN.md). It is written from a close read
of the public protocol reverse-engineering — above all third-eye's
[PROTOCOL.md](https://github.com/wllm-rbnt/third-eye/blob/main/PROTOCOL.md)
(MIT, checked byte-for-byte against USB captures of a real Android phone and an
iPhone) — plus the READMEs of gogglecast and goggle-3-liveview.

## 1. The stream on the phone-role path, precisely

These facts are **measured** by third-eye against real captures, not inferred. They
hold for the phone role; whether the OTG path sends the same resolution, bitrate and
keyframe rhythm is for the first run on goggles to show:

- Video and control share one length-prefixed multiplexer, the "LogicLink"
  tunnel: magic `55 CC`, then channel (1 byte), version `0x57` (1 byte), payload
  length (u32 little-endian), payload. Channel `0x4A` carries video; channel
  `0x49` carries DUML control frames.
- Concatenating every `0x4A` payload in arrival order gives a byte-exact H.264
  Annex-B elementary stream. No container, no timestamps, no per-frame header.
  Only NAL types 1, 5, 7, 8 and 9 occur.
- The stream is 1920x1080, 30 fps, H.264 High profile level 5.2, CABAC,
  `max_num_ref_frames = 1`, `pic_order_cnt_type = 2`. Measured bitrate
  6.0-7.1 Mbit/s; median picture 22.6-26.2 kB; IDR 53-184 kB.
- The goggles sends SPS+PPS and an IDR once a second (median period about
  1000 ms). A client that attaches at a random moment waits at most about one
  second and then decodes everything after it. There is exactly one SPS and one
  PPS for the whole session; nothing is renegotiated mid-stream.
- The traffic is bursty: an IDR arrives as up to 45 back-to-back video packets
  once a second, then the link is idle for the rest of the 33 ms frame period.
  A reader has to keep up with that burst, not just the average rate.
- No video flows until the client registers: two `0x00/0x88` requests from
  `mobile_app.0` to `fpga_air.1`. After that the app answers the goggles' DUML
  requests (identity `0x00/0x81`, heartbeat `0x00/0x88`) within a few ms.

## 2. The USB role, and the recommended path

One fact decides the implementation: who is the USB host.

- In phone mode (AOA 2.0 / iOS iAP2) the **goggles is the host** and the phone
  is the device. third-eye therefore runs on a board with a USB Device
  Controller (Raspberry Pi 4B, `dwc2`). An ordinary Windows PC is a host too, so
  it **cannot** simply be plugged in on this path.
- The goggles' **"OTG Wired Connection to Computer"** setting (Settings → About, last
  row) makes the goggles a USB **device** that streams its liveview. goggle-3-liveview ships
  Windows, macOS and Linux viewers on exactly this path (the goggles enumerates
  as a RNDIS network adapter). The computer stays the host — the role it already
  has for this project's PC-to-goggles feature.
- gogglecast (GogglesView) proves a plain computer gets the feed over USB-C with
  no dongle: H.264 passthrough decoded live, up to 59/60 fps, the raw stream
  recorded with no re-encode, and UDP MPEG-TS / RTMP / SRT / HLS output for OBS.

Seen on firmware 01.00.16.00, 18.12.2026 (a live look at a Goggles 3): "OTG Wired
Connection to Computer" is a submenu (Settings → About, last row), and it is greyed out
and cannot be changed while the USB cable is plugged into a computer: change it with the
cable out, then plug in. gogglecast's README says the same ("Unplug the goggles before
toggling it, then reconnect.").

**Open question, live check pending: "Share Liveview to Mobile Device via Wi-Fi" on or
off?** The sources disagree:

- DJI: the shortcut tile (5D button backward, third tile) shows the note "sharing
  liveview via USB not available when this enabled" (seen on firmware 01.00.16.00,
  18.12.2026).
- knpuma's working app: goggle-3-liveview's FPV-STUDIO.md says to turn it on; the name
  is misleading, in OTG mode it shares over the cable.

Until a live run settles it, the program's steps follow knpuma (turn it on; no picture
after 10 seconds: switch the tile off and on again). Earlier notes here called the pair
"OTG Wired Connection" + "LiveView sharing".

**Recommendation.** Build the receiver on the OTG device
path: the computer stays the USB host, the goggles is the device, and no gadget
emulation or extra board is needed. This is what `tools/goggles-recv` does; the
transport it uses is UDP (see the status note above), taken from goggle-3-liveview's
source.

## 3. What this repo already has

The receiver is mostly assembling pieces that already exist here:

| Piece | Where | State |
|---|---|---|
| DUML framing, CRC-8 (0x8C/0x77) and CRC-16 (0x8408/0x3692) | `orchestrator/duml.py` | done — the same framing the `0x49` control channel uses; the identity/heartbeat/registration replies are a small addition |
| H.264 Annex-B access-unit splitting, IDR detection | `eyepiece-pc/annexb.py` | done — reusable for assembling the `0x4A` video into access units |
| Hardware encode/decode selection (NVENC, QSV, AMF, VideoToolbox) | `eyepiece-pc/`, `mac/` | the encode side is done; the decode side for preview is new but small (a 1080p H.264 decode is light) |
| The "Goggles to PC / phone" UI tab | `docs/wip/u167-recv-tab.md` | the maintainer's WIP; this design is what fills it |

For the OTG path none of the DUML row is needed: the ingest and the stream-copy
recorder are in `tools/goggles-recv`, and the Annex-B and decoder rows serve the
preview. The LogicLink demux and the registration replies would be new code for the
phone-role path only.

## 4. Receiver architecture (as first drawn, for the phone-role path)

```
goggles (OTG / LiveView device mode)
   |  USB, computer is host
   v
[ingest]  read the liveview transport (RNDIS/IP or bulk, per the hardware check)
   v
[demux]   LogicLink "55 CC": channel 0x4A -> video, 0x49 -> control
   |                              (resync on the next 55 CC if a byte is lost)
   +-- control --> [duml]  answer identity 0x00/0x81 and heartbeat 0x00/0x88;
   |                      send the two 0x00/0x88 registration frames once
   v
[video]   concatenate 0x4A payloads -> Annex-B access units (annexb.py)
   +--> [record]  stream copy, no re-encode: MKV while recording (crash-safe),
   |              remux to MP4 on stop. Timestamps from arrival time; do not
   |              force -r unless the rate is confirmed (see 6.2).
   +--> [preview] hardware decode (D3D11VA / NVDEC / QSV / VideoToolbox)
        [obs]     optional: UDP MPEG-TS or SRT on localhost for OBS
```

Design notes:

- **Record by copy.** The Annex-B stream is already H.264; re-encoding would only
  add heat and loss. MKV while recording survives a crash; remux to MP4 on stop.
  This is what gogglecast does and what the PLAN asks for.
- **The burst.** An IDR is up to 45 back-to-back packets once a second. The
  ingest must queue the next read before the current packet arrives (third-eye
  sections 8.8 and 9.3); a bigger read buffer does not help, because a read never
  spans two transfers.
- **Joining mid-stream** costs at most about one second (wait for the next
  SPS+IDR). The UI should say "waiting for a keyframe", as gogglecast does.
- **Clean feed and the goggles' screen.** On Track A the goggles' own
  *Settings > Camera > Advanced Camera Settings > Camera View Recording* (CVR)
  decides what the stream holds. Public projects report: knpuma/goggle-3-liveview
  keeps CVR enabled when no aircraft is linked; AeroCrafter/Goggles3-Toolkit and
  gogglecast report CVR on = the goggles' own screen (OSD, menus, no drone needed),
  CVR off = the clean drone camera. Not yet checked on our goggles. On firmware
  01.00.16.00 the Advanced Camera Settings entry is not in Settings > Camera while
  no aircraft is linked (the list ends at "Air Unit Storage", seen 18.12), so CVR
  can be set only with the drone on. A DUML switch for that setting was not found
  in the public sources; a candidate is the `dji_sdrs_agent` settings (a PLAN open
  question). Until then the guide is a one-line menu instruction.

## 5. Track B (read-only first)

Track B taps the air unit's own stream inside the goggles — clean (no OSD) and up
to 1080p100 / 60 Mbps with Goggles 3 + O4 Pro. The repo's own firmware study
already has the leads (PLAN): `zv900_app_liveview_test.sh`,
`libWorkModeLiveview.so`, `app_liveview_pipe.json`, `RequestIFrameForLiveView`,
`_on_event_hdvt_set_sdr_liveview_mode`, `dji_sdrs_agent`.

The first step is read-only and answers one question: **can the decoder input be
read without touching the picture in the goggles?** If yes, Track B is a second
ingest in front of the same demux/record/preview pipeline above. If no, Track A
is the whole story. This needs the project's service mode and a hardware session;
it is not started here.

## 6. What only hardware can answer

This design is written from public reverse-engineering and the repo's code. These
need a real Goggles 3 (and ideally an O4 Pro air unit) and are **not** claimed
here:

1. That the OTG mode ("OTG Wired Connection to Computer") streams to our recorder at all. The transport
   itself is known from goggle-3-liveview's source: UDP, port 9003.
2. Whether the feed exceeds 1080p30 (gogglecast reports 59/60 fps "if the goggles
   send it"; third-eye measured 30). Whether that is the goggles' encoding mode
   or a firmware limit.
3. Latency — nobody has measured it (a PLAN open question).
4. Whether *Camera View Recording* can be toggled over DUML (for a clean feed
   driven from the PC).
5. The measured numbers the AGENT_PROMPT asks for: resolution, fps, bitrate,
   GOP/IDR interval, latency (stopwatch photo), CPU/GPU load, dropped frames over
   10 minutes, with the OSD on and off.

## Measured 18.12

On DJI Goggles 3, firmware 01.00.16.00, with the window's Goggles -> PC tab:

- **A new adapter after every power-on.** Each goggles power-on gives their RNDIS
  adapter a new MAC (seen 82-DD-02-05-96-FF, then 76-7C-CC-2F-DD-31). Windows then
  makes a new interface (new InterfaceGuid, same PnP instance
  `USB\VID_2CA3&PID_0020&MI_00\...`), and 192.168.60.1 is gone: the network state is
  `needs_setup` again after every power-on. The tab's network step (Set up USB
  network) fixes it in about 7 s, so Start now runs that step itself when the state
  is `needs_setup` (`gui/recv/api.py`). On a PC with the Windows default
  ConsentPromptBehaviorAdmin=5, the elevated Microsoft-signed powershell.exe
  auto-elevated with no prompt; other settings may ask once per power-on.
- **0 pictures from analog and from the home screen, with CVR at its default.** With
  analog on the goggles' screen (tinkerglass analog, stock USB mode) and with no drone
  on the DJI home screen, the goggles confirm the session but send 0 pictures.
  Camera View Recording was at its default and its state is unknown: without a linked
  aircraft the Advanced Camera Settings entry is not in Settings > Camera (the list
  ends at "Air Unit Storage"), so it could not be read or set. Public projects
  (knpuma/goggle-3-liveview, AeroCrafter/Goggles3-Toolkit, gogglecast) report that
  with CVR on the stream is the goggles' own screen (OSD, menus, no drone needed),
  not only the O4 aircraft picture; not yet checked on our goggles. So this result
  does not show that analog or the goggles' menus cannot come through; the check with
  CVR on (set with the drone on) is pending. A way through our own screen capture on
  the goggles is being built as well.

## Measured 18.12: the same stream inside the goggles, and the two paths

On the same DJI Goggles 3 (firmware 01.00.16.00), from an adb shell on the goggles:

- **Port 9003 is open inside the goggles too.** UDP 9003 belongs to `dji_sw_uav`, bound
  to 0.0.0.0, on stock goggles and in this program's service mode alike. Our stream
  request (`gui/recv/live_protocol.py`) sent from the goggles themselves to
  127.0.0.1:9003 gets the same answers as over the USB network.
- **The tile decides.** "Share Liveview to Mobile Device via Wi-Fi" off: the session is
  confirmed (type 0) and about 10 status datagrams a second come (type 1), no video.
  On: about 570 video datagrams a second, about 7 Mbit/s, 1920x1080 High. DJI's own
  dialog says USB sharing is unavailable while the tile is on; that is not so for this
  path. The goggles switch the tile off at every power-on. Start in service mode switches
  it on itself (`gui/recv/share_switch.py`: DJI's `/system/bin/test_binder`, menu 9 get and
  8 set of `liveview_wifi_share_enable_state`, three fixed commands, as DJI's own
  `test_wifi_share_switch.sh`); Stop switches it back off only when Start did. Refused
  (Album playback) or failed: the tile stays as it is, one line in the run log.
- **It is the goggles' own screen.** Menus, the tile bar, the OSD and the Album grid
  come through, no aircraft needed. During full-screen Album playback DJI stops the
  share (0 video datagrams); back on the grid it resumes.
- **Joining a running encoder gives no IDR.** A session that joins while DJI's encoder
  already runs gets SPS/PPS about every 10 frames and non-IDR slices only. The preview
  command gave 0 pictures from 654 such units; with ffmpeg's `-flags2 +showall` it gave
  487 (`gui/recv/preview.py`). A session that starts the encoder gets an IDR first.
  Measured later the same day in service mode: no IDR even after 20 s with no client.
  The stream is intra refresh (the picture is whole about 17 frames after the first
  SPS) with a private SEI (payload type 240) in every frame.
- **Recording such a stream.** `ffmpeg -c copy` to MP4 drops every packet before the
  first keyframe, and there is none: Record made a 262-byte MP4 with exit code 0, and
  the old `Recording.finish` called it saved and deleted the .h264 (the recording was
  lost). Now (`gui/recv/record.py`, `gui/recv/h264.py` `with_recovery_point`): when the
  first written unit has no IDR and no recovery point SEI, one standard H.264 recovery
  point SEI (`00 00 00 01 06 06 02 0A 84 80`, recovery_frame_cnt 20) goes right after
  its SPS/PPS; the video bytes are unchanged and streams with an IDR stay byte for byte.
  ffmpeg then marks that frame as the keyframe (measured: 18.5 MB, 15.8 s, 770 frames
  that plain ffmpeg decodes, the first one clean). The remux also has `-copyinkf`, and
  an MP4 smaller than half the .h264 counts as failed: the .h264 stays.
- **When the picture stops in service mode** the cable is still in (adb answers), so
  the tab says the goggles stopped sharing (`shell.rx_msg_share_paused`: full-screen
  Album playback; the same session resumes on the grid), not "check the cable".

So the tab has two paths to the same service, and Start picks one (`gui/recv/api.py`):

1. **Stock goggles: the USB network.** "OTG Wired Connection to Computer" on, the PC on
   192.168.60.1, UDP to 192.168.60.2:9003 (`UdpLiveSource`). Needs the network step,
   which Windows may confirm once per goggles power-on.
2. **Service mode: the adb relay.** When an adb Goggles 3 is found (the launcher's own
   `Adb.find_goggles`: `ro.product.device` must be `e3t_zv902`, never the first adb
   device), `AdbLiveSource` copies our relay `tools/goggles-recv/lvrelay/lvrelay.c`
   (built by its `build.sh`, Android NDK r26d, `-O2 -s -fno-ident`, dynamic; the same
   bytes on Windows and macOS; SHA-256 pinned as `RELAY_SHA256` in `gui/recv/source.py`) to `/data/local/tmp/ggl_lvrelay` only when the
   goggles have other bytes there, and runs
   `adb exec-out "/data/local/tmp/ggl_lvrelay - 0 2>/dev/null"`. The relay sends the
   stream request and acknowledgements to 127.0.0.1:9003 and writes each datagram,
   unchanged, to its stdout; the PC splits the pipe by the 15-bit length in each header.
   No PC network, no administrator permission, no reboot; nothing is written on the
   goggles outside `/data/local/tmp`, no property is set, no process is signalled. When
   the session is confirmed but no video comes for 4 s, the tab asks for the tile.
   The relay acknowledges the last part of a unit before it writes it, and writes stdout
   through a 256 KiB buffer, once per unit. Measured 18.12 (same home screen, 10 s,
   frame_num of every slice): writing each datagram unbuffered and acking after the
   write let the adb pipe delay the ack, and DJI's sender dropped whole frames (29 gaps
   in 260 slices; about 35 units/s in the program instead of 50; a Record file had 61
   gaps in 393 slices). Ack first with buffered output: 289 slices, 0 gaps, 55 units/s.
   The dropped frames never show as broken units (`dropped_units` stays 0).

## Album playback: the PC plays the same file (18.12)

Full-screen playback in the goggles' Album switches DJI's media service to workMode 8,
and DJI itself stops the display capture ("Workmode stop liveview lcdc", "Workmode stop
wifi share pipe"); a request to share again in that mode is refused, and tinkerglass'
Screen Cast reads the same capture, so it freezes too. There is no source of the
goggles' screen while a file plays. So in service mode the PC follows the goggles' own
log and shows the same file (`gui/recv/playback.py`):

- **The log.** `adb exec-out logcat -v time -T 1` (never `logcat -c`) while the tab
  receives over adb. Start: `"[player]to play file", "<path>"`; position about every
  11 ms: `gs_player: msg:MEDIA_NOTIFY_TIME, cur time:<ms> ms` (within about 0.1 s of
  the wall clock); end: `MEDIA_PLAYBACK_COMPLETE` / `play to the end of file` (the
  goggles hold the last frame); exit: `"[player] WorkMode changed to ", 1` or
  `Player page is destroyed`. OmxPlayerCore's `onEos` is not used: it also comes on
  BACK. No pause or seek line exists: a position that stands still for 0.4 s is a
  pause, a jump of more than 1 s a seek.
- **The path is untrusted.** Only `/mnt/media_rw/sdcard0/` + letters, digits and
  `_ ./()+-`, at most 200 characters, `.MOV`/`.MP4`, no `..`, no `//`; anything else is
  "file not shown". It goes to `adb pull` as one argv element; the one shell command
  (`stat -c '%s %Y'`) has it in single quotes.
- **One copy.** `%LOCALAPPDATA%\ShramkoGogglesLink\playback-cache`, named by a hash of
  path, size and time (never the goggles' name), 8 GB, least recently used out first.
  adb pull runs about 30 MB/s; the tab says "copying the file from the goggles: NN%".
- **The picture.** ffmpeg `-ss <goggles' position> -re`, no sound, the live preview's
  width and MJPEG settings, into the same FrameHub; started again on a seek or a drift
  over 0.5 s; on pause and at the end only this ffmpeg is killed (the last picture
  stays); on exit it stops and the live picture returns when DJI's share resumes.
  ffmpeg 6.1+ reads the first half second at once, so right after a start the PC can be
  up to 0.5 s ahead.
- **Limits.** A file that was already playing when Start was pressed is not shown (its
  start line was before `-T 1`). Record stays live-only: it records the goggles' share,
  and during playback there is none, so nothing of the file is recorded.

## Service mode on Start (Windows, 18.12)

Service mode is gone at every goggles power-on, so right after it Start took the OTG
network path, where DJI's share tile has to be switched on by hand in the goggles' menu.
Now, when one DJI Goggles 3 is on USB in normal mode, Start first brings it into service
mode and then takes the adb path, which switches the tile on itself: after power-on the
person presses Start and gets the picture. It is the same reach as the PC -> goggles
Start and the Analog FPV panel use (the launcher's `reach_service_mode`, through
`reach_within`), only on the person's own Start, never in the background. Service mode is
temporary root: nothing is installed by this step and it ends when the goggles are
switched off. DJI Assistant 2 is never closed (`close_assistant=False`; open = the step is
not tried). The step runs in a thread of its own and ends after 90 s at most (the same
limit the PC -> goggles reconnect gives this reach; it covers the minute Windows may take
to attach the service-mode interface the first time; without it goggles that are off but
charging would keep the tab waiting). Two Goggles 3, tinkerglass' USB mode, the time limit
or any failure: one run-log line and the OTG path, as before. Not on macOS.

## 7. Suggested next step

A hardware session that runs `tools/goggles-recv`, confirms 6.1, and records one
10-minute clip by stream copy with the numbers from 6.5. After it: the preview and
the MKV/MP4 output, which can be written and tested without any goggles.

## Credits and licences

Protocol facts: third-eye (wllm-rbnt, MIT) PROTOCOL.md, read as a description;
gogglecast (Kristian-Buriasco, GPL-3.0-or-later) read-only, nothing copied;
goggle-3-liveview (knpuma, MIT). This project is AGPL-3.0-or-later. No code from
the GPL project is copied; the DUML and Annex-B pieces named in section 3 are
this repository's own.