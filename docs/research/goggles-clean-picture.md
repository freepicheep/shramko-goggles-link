# A clean Goggles 3 picture without the OSD — which switch really does it?

Research for [issue #282](https://github.com/AndriiShramko/shramko-goggles-link/issues/282)
(part of [#229](https://github.com/AndriiShramko/shramko-goggles-link/issues/229)), 2026-12-13.
Read-only: public sources only, no commands on any goggles.

## The questions

1. Is the goggles' own **Camera View Recording** setting the honest way to get a clean
   picture, and where exactly is it in the menu?
2. Can a PC switch it — through a field of the liveview handshake or a DJI control
   message?

## 1. The setting and its menu path

The menu path is the same in every source that names it:
**Settings > Camera > Advanced Camera Settings > Camera View Recording**.

- [third-eye](https://github.com/wllm-rbnt/third-eye) README: "DJI OSD can be removed
  from the stream. For this, in the goggles menu, go to Settings -> Camera -> Advanced
  Camera Settings then toggle 'Camera View Recording'."
- [gogglecast](https://github.com/Kristian-Buriasco/gogglecast) README: "To get a clean
  picture, turn the overlay off on the goggles: Settings > Camera > Advanced camera
  settings > Camera View Recording > off. Or crop it out (Settings > Display > Output
  framing)." The same README: "The goggles draw their own overlay (flight data, battery,
  link strength, storage warnings) into the video they send, so it also appears in OBS,
  recordings and streams. With a drone linked, the camera picture sat in the middle of
  the frame at about 70% of its width and height, with the overlay in the margins."
- [goggle-3-liveview](https://github.com/knpuma/goggle-3-liveview) README, its "Without
  a linked aircraft" section: "Keep Camera View Recording enabled under Settings →
  Camera → Advanced Camera Settings, along with OTG and LiveView sharing."
- Our own [PLAN.md](../goggles-to-device/PLAN.md) and
  [RECEIVER-DESIGN.md](../goggles-to-device/RECEIVER-DESIGN.md) name the same path.

So yes — it is the honest way: a goggles-side setting, no PC control and no root needed.
The feed `tools/goggles-recv` records is taken after the goggles composite it (PLAN:
"Track A: the goggles' Camera View Recording setting decides. The feed is taken after
compositing."), which is why the overlay is in the recording at all.

## The direction of the toggle — the sources disagree

- **gogglecast** (real Goggles 3, drone linked, tested): **off → clean picture**
  ("Camera View Recording > off").
- A YouTube explainer for **Goggles 2** (same setting name,
  <https://www.youtube.com/watch?v=xmSQBHod5nE>): "If you want to record in your DJI
  Goggles 2 and include all of the menus and OSD elements, you'll need to enable 'Camera
  View Recording.' To record a clean v[ideo]…" → **enable → OSD in; disable → clean**.
- **third-eye**: "toggle" — no direction given.
- **goggle-3-liveview** (bench, no drone linked): "keep enabled" — no direction about the
  OSD in its README; the update of 18.12 below shows why it fits off → clean.
- Our **PLAN.md** and **issue #282** said (until 18.12) the opposite of the two sources
  above: "The OSD is baked into the picture unless the goggles' own setting … Camera View
  Recording is on; then the pilot still sees the OSD and the feed is clean." PLAN,
  RECEIVER-DESIGN and AGENT_PROMPT were corrected 18.12 (update below).

The two sources that state a direction (gogglecast's real-device test; the Goggles 2
explainer) agree: **off → a clean picture**. PLAN/issue's "on → clean" is the outlier and
looks like a misreading of the READMEs. It is **not confirmed** on a specific Goggles 3
firmware — the issue asks Goggles 3 owners to comment where the setting is and their
firmware version, and that confirmation settles it. The one-line README instruction goes
with the tested direction (off) and points at this issue.

## Update 18.12: what CVR on and off give, and where the entry hides

Our PLAN, RECEIVER-DESIGN and AGENT_PROMPT said CVR on = a clean feed. Public projects
report the opposite, and it is **not yet checked on our goggles**:

- **knpuma/goggle-3-liveview** README, "Without a linked aircraft": keep Camera View
  Recording enabled under Settings → Camera → Advanced Camera Settings, along with OTG
  and LiveView sharing.
- **AeroCrafter/Goggles3-Toolkit** and **gogglecast** report: with CVR on, the stream is
  the goggles' own screen (OSD, menus, no drone needed); with CVR off, the clean drone
  camera.

That fits knpuma's bench note: with no drone there is no drone camera, so only CVR on
gives a picture (our reading, not a quote). Seen 18.12 on firmware 01.00.16.00: the
**Advanced Camera Settings** entry is not in Settings → Camera while no aircraft is
linked (the list ends at "Air Unit Storage"), so CVR can be set only with the drone on.
Our 18.12 run (analog on the goggles' screen, or the home screen with no drone: 0
pictures) had CVR at its default, state unknown; the check with CVR on is pending.

## 2. Can a PC switch it?

**No public switch was found — neither in the handshake nor in a control message.**

- The handshake carries no such field: the 48-byte subscription is a constant body in
  every public implementation (see [goggles-liveview-bitrate.md](https://github.com/AndriiShramko/shramko-goggles-link/pull/329),
  issue #281) — no quality or OSD field in it.
- PLAN: "A DUML switch for Camera View Recording was not found (L); a candidate is the
  settings of `dji_sdrs_agent`." RECEIVER-DESIGN repeats it as an open question.
- `dji_sdrs_agent` — the only public description found is the Goggles 3 firmware deep
  dive ["На сколько глубока кроличья нора? DJI Goggles 3 изнутри"](https://habr.com/ru/articles/1119314):
  it is the "опекун SDR-модема: заливает прошивку, NVRAM, калибровка" (guardian of the
  SDR modem: flashes firmware, NVRAM, calibration); it switches the modem's multi-type
  firmware per bound aircraft family (`sa_switch_multi_firmware`; the author's active
  type was `za530_pro` = O4 Air Unit Pro) and lives on DUSS host `vt_gnd` index 4,
  routing `camera`, `mobile`, `glass`. Nothing in it is documented as an OSD or Camera
  View Recording setting — the PLAN candidate is **not confirmed** by the only public
  source that describes the agent.
- What that deep dive does document as external control (none of them an OSD switch):
  DUML commands over the USB bulk interfaces (`duss_shell`, `dji_mb_ctrl` — "a debug
  console" with root); DCS parameter export/import (`dji_config_store`); the `dji_wlm`
  radio ability flags (frequency bands, channel width, `hybrid_liveview`,
  `tunnel_forward`…); the 218 KB `/system/etc/dji.json`; `LD_PRELOAD` into `dji_glasses`
  for custom overlays (OpenDJI's loader); and the MDC channel `VIRTUAL_LIVEVIEW_GLS`
  (the composited video+GUI duplicated as a stream).
- [SquirrelCast](https://xnuclearsquirrel.github.io/SquirrelCast-Public/) does not name
  the setting either; its manual pages were not found to describe an OSD switch.

**Where a switch would hook in** (described, not written, as the issue asks): the OTG /
RNDIS path `tools/goggles-recv` uses has a "LogicLink tunnel and no DUML registration"
(RECEIVER-DESIGN) — DUML commands are not available on it. A PC-side switch would need
either the libusb path (gogglecast-style: the `0x49` bulk interface carries DUML control
frames; the DUML framing already exists in `orchestrator/duml.py`) or the project's
service mode (PLAN Track B, root). Neither has a published Camera View Recording command
id, so today the menu is the only known switch.

## What could not be confirmed

- The toggle direction on a specific Goggles 3 firmware: the sources disagree (above);
  community confirmation is invited in the issue.
- Whether `dji_sdrs_agent` or any other on-device service exposes a Camera View
  Recording / OSD setting — the only public description of the agent is about the SDR
  modem's firmware and NVRAM.
- What the feed holds with CVR on and no drone linked: AeroCrafter/Goggles3-Toolkit and
  gogglecast report the goggles' own screen (update 18.12); not yet checked on our goggles.
- Whether the `hybrid_liveview` ability flag relates to the OSD/compositing (name only,
  no public description).
- The Goggles 2 explainer is a YouTube video about recording, not the OTG feed; it
  corroborates the setting's meaning but is not the same path.

## Findings

| # | Finding | Source |
|---|---------|--------|
| 1 | The menu path is consistent everywhere: Settings > Camera > Advanced Camera Settings > Camera View Recording | third-eye, gogglecast, goggle-3-liveview READMEs |
| 2 | The overlay is drawn by the goggles into the video they send (flight data, battery, link strength, warnings) | gogglecast README |
| 3 | It is the honest way: a goggles-side setting, no PC control, no root | PLAN / RECEIVER-DESIGN + the READMEs |
| 4 | Direction: the two sources that state one agree **off → clean picture**; PLAN/issue's "on → clean" was the outlier (PLAN corrected 18.12: CVR on = the goggles' own screen per AeroCrafter/Goggles3-Toolkit and gogglecast; not yet checked on our goggles) | gogglecast README; YouTube (Goggles 2); third-eye; goggle-3-liveview; AeroCrafter/Goggles3-Toolkit |
| 5 | No public DUML switch for the setting; `dji_sdrs_agent` is documented as the SDR modem's firmware/NVRAM guardian, not an OSD switch | PLAN; RECEIVER-DESIGN; Habr deep dive |
| 6 | A PC-side switch would need the libusb/DUML path or service mode; the OTG path carries no DUML | RECEIVER-DESIGN |
| 7 | The handshake carries no OSD/quality field (constant body) | [goggles-liveview-bitrate.md](https://github.com/AndriiShramko/shramko-goggles-link/pull/329) (#281) |