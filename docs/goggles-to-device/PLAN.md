# Goggles to device: plan

Status: research, with a first piece of code: [tools/goggles-recv](../../tools/goggles-recv/README.md) records the Goggles 3 liveview on a Windows PC (the R1 recorder). It has not been run on real goggles yet. Nothing else here is built, and nothing is promised or dated. Written for programmers; people who want to help with their own AI agent start with [AGENT_PROMPT.md](AGENT_PROMPT.md).

## Goal

Today the program sends a PC picture to the goggles. This plan covers the other direction: take the picture the goggles show and put it on a device, first a PC, then Android, then iPhone.

The wish behind it: record the goggles' picture at the highest resolution, bitrate and fps they can give, because DJI's own liveview is weak. The PC must not overheat and must keep up. OSD and telemetry stay in the goggles; the PC feed should be clean, switchable from the PC if that turns out to be possible.

## What exists

Facts from README pages read in the research; the code was not run. Confidence: H = stated in the README, M = medium, L = inference.

| Project | Goggles | How it gets video | Output | Licence |
|---|---|---|---|---|
| [wllm-rbnt/third-eye](https://github.com/wllm-rbnt/third-eye) | Goggles 3 (H) | A Linux board (Raspberry Pi 4B) acts as the phone: USB raw-gadget, AOA 2.0 or the iOS role (iAP2) without an MFi chip | H.264 Annex-B, 1920x1080, 30 fps, bytes as on the wire; record with `-c copy` (H). Bitrate not given | MIT |
| [knpuma/goggle-3-liveview](https://github.com/knpuma/goggle-3-liveview) | Goggles 3 | Goggles setting "OTG Wired Connection to Computer" plus "Share Liveview to Mobile Device via Wi-Fi" (on or off is an open question, see RECEIVER-DESIGN section 2); the goggles appear as a USB network adapter (RNDIS) and send UDP from 192.168.60.2:9003 (H, read in its code) | Preview 1080p, recording re-encoded to MPEG-4 mp4 without sound; the stream is H.264 (H). Bitrate not named | MIT (FFmpeg LGPL) |
| [Kristian-Buriasco/gogglecast](https://github.com/Kristian-Buriasco/gogglecast) | Goggles 3 | USB-C, own reverse of the protocol, libusb daemon | H.264 passthrough; up to 59/60 fps "if the goggles give it" (tests saw 35 and 60); about 30 fps is the goggles' encoding mode (M) | GPL-3.0-or-later |
| [SquirrelCast](https://xnuclearsquirrel.github.io/SquirrelCast-Public/) | O3/O4 goggles, Goggles 3 | An Android phone on USB-C to the goggles; Windows receiver over the goggles' Wi-Fi sharing | WebRTC/RTSP; frame parameters not named | Closed source |
| [samuelsadok/dji_protocol](https://github.com/samuelsadok/dji_protocol) | Goggles N3 (checked), Mavic Pro RC | `usb_mobile_protocol.md`: iOS role by MFi, interface 1 alt 1, DUML plus video on port 22346; N3 needs two DUML start commands repeated every 5 s (H) | Raw H.264; size not named | None stated |

Not found: any public USB-video reverse for Goggles 2 or Integra (searched, M). One comment says only DJI Fly works on Goggles 2; not verified.

Licences. Our project is AGPL-3.0-or-later.
- MIT code (third-eye, goggle-3-liveview) may be reused with its notice.
- GPL-3.0-or-later (gogglecast) can be combined with AGPL-3.0 (section 13 of both), but we ask the author first and credit them. Until then it is read-only: we read it as a protocol description and copy nothing.
- No-licence code (dji_protocol): facts only, no code.

## What the air unit can give

- O4 Air Unit Pro: 1080p at 30/48/50/60/100 fps ([DJI specs](https://www.dji.com/o4-air-unit/specs), H). With Goggles 3 and Avata 2 the maximum is 60 Mbps; 100/130 Mbps seem to be recording rates on the unit, not the link (M).
- Every public USB or Wi-Fi reverse found gives 1080p30. The goggles' liveview branch seems to cut the picture below what the goggles show (M). That is the "weak DJI quality" to beat.
- No public numbers for O3, plain O4, Avata 2, Neo or the N3 combo (L).
- Our own firmware study of Goggles 3 and N3 (`docs/research/n3/`) has leads: `zv900_app_liveview_test.sh`, `libWorkModeLiveview.so`, `app_liveview_pipe.json`, `RequestIFrameForLiveView`, `_on_event_hdvt_set_sdr_liveview_mode`, `dji_sdrs_agent`.

## Two tracks

### Track A: DJI liveview over USB, no root (start here)

Goggles 3 first. Use the public ways above: the RNDIS "OTG Wired Connection to Computer" path, the libusb protocol, the phone-role emulation, and for N3 the MFi-role protocol.

What it gives: H.264, 1080p, about 30 fps (possibly up to 60). What the picture holds is set by the goggles' own setting Settings > Camera > Advanced Camera Settings > Camera View Recording (CVR). Public projects report: knpuma/goggle-3-liveview says to keep CVR enabled when no aircraft is linked (with OTG and LiveView sharing); AeroCrafter/Goggles3-Toolkit and gogglecast report that with CVR on the stream is the goggles' own screen (OSD, menus, no drone needed), and with CVR off it is the clean drone camera. Not yet checked on our goggles. Seen 18.12 on firmware 01.00.16.00: the Advanced Camera Settings entry is not in Settings > Camera while no aircraft is linked (the list ends at "Air Unit Storage"), so CVR can be set only with the drone on.

The goggles composite and encode this stream, so its ceiling is DJI's liveview ceiling. Whether it is a pass-through of the air unit or a re-encode in the goggles is unknown.

### Track B: the air unit's own stream, tapped inside the goggles (advanced, Goggles 3 and N3)

The air unit sends up to 1080p100 and up to 60 Mbps with Goggles 3 + O4 Pro (DJI specs). The goggles draw the OSD later, so this stream would be clean by nature. The OSD could be drawn on the PC from the MSP DisplayPort data, if that data can be read (L; not shown publicly).

It needs the project's service mode (root until the goggles are powered off; files only in `/vendor/natartos/` and `/data/local/tmp/`; never `/system`). First research step, read-only: find out whether the decoder input can be read without touching the picture in the goggles. Track B uses only the project's service mode and its rules.

### Goggles 2 and Integra

No public USB liveview protocol. The first step is a USB capture of DJI Fly talking to the goggles on Android: usbmon on a rooted phone, a hardware USB analyser, or a gadget board like third-eye. Owners of these goggles do the capture; we review it.

## PC pipeline (same for both tracks)

Receive, then split:

1. Record by stream copy, no re-encode. MKV while recording (survives a crash), remux to MP4 on stop. Take timestamps from the arrival time or from the stream's own counter. The raw Annex-B stream has none: do not force a fixed `-r` unless the rate is known (third-eye uses `-copyinkf -r 30` for 30 fps; at 59/60 fps a real counter is needed). The stream sends SPS/IDR about once a second, so joining mid-stream costs up to about 1 s (H).
2. Preview with hardware decode (D3D11VA, NVDEC, QSV, VideoToolbox). A 1080p H.264 decode is small for the CPU (L, general experience).
3. Optional local output for OBS: SRT or UDP/MPEG-TS on localhost; RTSP later. SquirrelCast shows RTSP/WebRTC is what OBS users expect.

Re-encode only when the user asks for another size, bitrate or fps (for example a live stream). Use the hardware encoders the program already selects (NVENC, QSV, AMF, VideoToolbox) with the same fallbacks and caps. Software x264 is the last resort and shows a heat warning. The default is copy: near-zero CPU, nothing to overheat.

Settings in the tab:
- source: what the goggles can give, read from them, not assumed
- record on/off, folder, container, segment length, disk-space guard
- preview on/off
- OBS output on/off
- re-encode off, or a target
- clean feed (OSD off in the feed): through the goggles' setting if it can be set over DUML, else a one-line how-to for the menu. A DUML switch for Camera View Recording was not found (L); a candidate is the settings of `dji_sdrs_agent`.

Measure, do not assume. Each prototype logs resolution, fps, bitrate, GOP/IDR interval, latency (photo of a stopwatch seen through the goggles next to the PC clock, as in our latency gate G9), CPU and GPU load, and dropped frames over 10 minutes. Do this with OSD on and off.

## Mac

Three open tasks: what a Mac sees when Goggles 3 share their picture ([#263](https://github.com/AndriiShramko/shramko-goggles-link/issues/263), ten minutes, no code); a Mac version of the recorder ([#262](https://github.com/AndriiShramko/shramko-goggles-link/issues/262)); a player and a recorder that can be started without goggles ([#264](https://github.com/AndriiShramko/shramko-goggles-link/issues/264)).

## Android

USB host API (plus libusb where needed), MediaCodec for preview, MediaMuxer for recording; the same settings as the PC. AOA (goggles as USB host, phone as accessory) is how DJI Fly works. third-eye shows the goggles open the stream to a phone role, and SquirrelCast works this way with a phone on USB-C (H).

## iPhone

Direct USB needs Apple MFi (iAP2). It is not open to us. third-eye gets around it only by faking the role on a board without an MFi chip. The realistic path is a relay from the PC or Android over Wi-Fi (WebRTC or LL-HLS) to a browser on the iPhone (M).

## OSD and clean feed

- Track A: the goggles' Camera View Recording setting decides. The feed is taken after compositing.
- Track B: the stream is clean; the OSD overlay on the PC needs readable MSP DisplayPort data (unknown).
- Switching the setting from the PC is unknown; see above.

## UI tab (a later lane, not in this PR)

Two tabs at the top of the window: "PC to goggles" (today's window) and "Goggles to PC / phone". Until the first working prototype, the new tab is honest: research status, what works where, how to help (the issue, this plan, the prompt), like the Analog Link panel. Then the real controls above.

## Milestones (no dates)

- R0: this plan, the prompt, the issue.
- R1: Track A PC receiver for Goggles 3: record by copy ([written, not run on goggles yet](../../tools/goggles-recv/README.md)), preview, measured numbers.
- R2: the tab with real controls, clean-feed switch, OBS output.
- R3: Track B research on Goggles 3 and N3, read-only first.
- R4: Android.
- R5: iPhone relay.
- Goggles 2 / Integra when someone brings a USB capture.

## Open questions

- The maximum liveview of Goggles 3 above 1080p30, and whether firmware or the liveview encoder limits it.
- Whether Goggles 2 / Integra have a liveview branch at all, and its USB format.
- Whether the stream is an air-unit pass-through or a re-encode in the goggles.
- Latency: nobody has measured it.
- Reading the OSD data separately; a DUML switch for Camera View Recording.
- Whether N3 needs the same OTG setting as Goggles 3.
- Last-commit dates of the projects above (the pages did not show them).

## Safety

Read [AGENTS.md](../../AGENTS.md) and the "Device-safety rules" in [00-common.md](../wip/train-plan/00-common.md) before touching goggles. In short: start read-only; never write `/system`; one program on the goggles' USB at a time; Track A must not need root; Track B uses only the project's service mode. Never claim "no root", "fully reversible" or "no permanent modification". If unsure, stop and ask in the issue.

## Credits

third-eye (wllm-rbnt, MIT), goggle-3-liveview (knpuma, MIT), gogglecast (Kristian-Buriasco, GPL-3.0-or-later), SquirrelCast (XNuclearSquirrel), dji_protocol (samuelsadok). Their facts are used as stated in their pages; any code reuse will keep their notices.
