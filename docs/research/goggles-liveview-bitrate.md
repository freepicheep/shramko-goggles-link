# Can the PC choose the Goggles 3 liveview bitrate in the handshake?

Research for [issue #281](https://github.com/AndriiShramko/shramko-goggles-link/issues/281)
(part of [#229](https://github.com/AndriiShramko/shramko-goggles-link/issues/229)), 2026-12-13.
Read-only: public sources only, no commands on any goggles.

## The question

The receiver starts the Goggles 3 liveview ("OTG Wired Connection to Computer" + "Share Liveview to Mobile Device via Wi-Fi": the goggles
appear as a RNDIS network adapter and stream UDP from 192.168.60.2:9003) with a fixed 48-byte
handshake — `create_handshake()` in
[tools/goggles-recv/live_protocol.py](../../tools/goggles-recv/live_protocol.py). Some of its bytes
look like parameters (`0x64 0x00` repeats, `0xc0 0x05`). Does any of them set the bitrate, quality
or frame rate — or does the goggles' firmware fix the stream whatever we send? The answer decides
whether a `--bitrate` option can exist at all.

## The handshake, byte by byte

The 48 bytes the receiver sends (session id random per connection, checksum computed):

```
30 80 [session lo] [session hi] 00 00 00 [xor]
d0 e9 64 00 64 00 c0 05 14 00 00 0a 00 64 00 64
00 c0 05 14 00 00 64 00 14 00 64 00 c0 05 14 00
00 64 00 01 01 04 0a 02
```

What the public sources document about the fields:

| Bytes | Value | What is documented |
|---|---|---|
| [0:2] | `30 80` | length 48 with the top bit set — [dji_protocol, udp_protocol.md](https://github.com/samuelsadok/dji_protocol/blob/master/udp_protocol.md): "Bits 14:0: Packet length (equal to the length of the UDP payload). Bit 15: unknown (always 1)." |
| [2:4] | session id | random per connection — [gogglecast, design.md](https://github.com/Kristian-Buriasco/gogglecast/blob/main/docs/design.md): "Session id must be random per connection… Reusing a fixed value was an observed bug that broke IDR delivery on reconnect." |
| [4:6] | `00 00` | sequence number, zero for all types except the video/telemetry ones — dji_protocol, udp_protocol.md |
| [6] | `00` | packet type — gogglecast, design.md: "Packet types: `0x00` handshake, `0x01` telemetry, `0x02` video, `0x04`/`0x06` ack."; dji_protocol observed `0x00`…`0x06` |
| [7] | xor | XOR of bytes 0..6 — dji_protocol, udp_protocol.md; gogglecast, design.md |
| [8:10] | `d0 e9` | dji_protocol, udp_protocol.md: "Seed for the sequence numbers of type 0x02 and type 0x05 packets. Lower 3 bits should probably be 0b000." (`0xe9d0 & 0b111 = 0`, consistent) |
| [10:48] | the rest | dji_protocol, udp_protocol.md: "**unknown**". Recurring values: `0x64`=100 (×8), `c0 05`=1472 (×3), `0x14`=20, `0x0a`=10, tail `01 01 04 0a 02`. No public source decodes any of them. |

The readings that fit (inference, not confirmation): 1472 = 1500 − 28, the Ethernet MTU payload;
20 = the offset where the video payload starts (8-byte outer header + 12-byte sub-header, per
gogglecast, design.md); 100 = a percentage-like constant. None of them is documented anywhere as
bitrate, quality or fps.

## The same body in three independent implementations

1. **knpuma/goggle-3-liveview** (MIT) — the C probe
   [main.c](https://github.com/knpuma/goggle-3-liveview/blob/main/Sources/GogglesRNDISProbe/main.c)
   and the C# [LiveProtocol.cs](https://github.com/knpuma/goggle-3-liveview/blob/main/Windows/Goggles3.Core/LiveProtocol.cs)
   hardcode the same 48 bytes; only the session id and the checksum change at run time. No setting
   of any kind touches the packet. Our `live_protocol.py` is a faithful port of that C# session.
2. **Kristian-Buriasco/gogglecast** (GPL-3.0-or-later) — "The protocol is reverse-engineered"
   ([README](https://github.com/Kristian-Buriasco/gogglecast)); its [design.md](https://github.com/Kristian-Buriasco/gogglecast/blob/main/docs/design.md)
   documents the same 40-byte body verbatim ("the 40-byte constant body, giving a 48-byte packet"),
   "sent once at connect, and re-sent whenever no data has arrived for 2 s".
3. **samuelsadok/dji_protocol** — [udp_protocol.md](https://github.com/samuelsadok/dji_protocol/blob/master/udp_protocol.md)
   documents DJI's UDP protocol for a *different device family* (the DJI Go 4 app and a Mavic Pro
   drone, 192.168.2.x / 192.168.42.x, phone side port 12346 like the goggles' probe) and its
   example handshake shows the same outer header and the same 40-byte body from offset 0x08. The
   body is a constant of DJI's UDP protocol family, not a per-quality parameter set.

A fourth project, **wllm-rbnt/third-eye** (MIT), uses a different transport — the goggles as USB
host with a phone role and a `55 CC` tunnel multiplexer ([README](https://github.com/wllm-rbnt/third-eye))
— and likewise has no quality control: "Not implemented: audio (none is carried), and any control
over resolution or frame rate (the stream is 1920×1080 at 30 fps)."

## The comparison the issue asked for: two quality settings

**Not found publicly.** No source publishes this handshake captured at two different quality
settings, and no source publishes an experiment that varies one body byte and re-measures the
stream. What the public record does show:

- The body is byte-identical across the three implementations and two device families above. If it
  encoded a quality choice, it is the only constant in the protocol.
- gogglecast, design.md: the wire protocol "carries **no presentation timestamp** — only a frame
  number that wraps at 256"; the only outbound control ever attempted is a best-effort DUML I-frame
  request (`02:B3`, `camera_get_app_request_i_frame`), which "does not reliably produce an IDR.
  Treat as non-functional."
- gogglecast, [parity-results.md](https://github.com/Kristian-Buriasco/gogglecast/blob/main/docs/parity-results.md),
  measured on a real Goggles 3: 1920×1080 H.264 High Profile Level 5.2, ~56.7 fps steady state,
  8245 kbps average over a 42 s window; another run 31–40 fps at ~5.0–5.9 Mbps, attributed to "a
  link/RF variable, not a regression". The fps ceiling "is a property of the goggles' encoder
  output rate", and the [README](https://github.com/Kristian-Buriasco/gogglecast) says "Frame rate
  is ~30 fps: that is determined by the goggles' own encode mode, not by the app." The only
  goggles-side action found: toggling "Share Liveview to Mobile Device via Wi-Fi" makes the encoder
  emit a fresh SPS+IDR — an on/off trigger, not a quality control.

## Conclusion

**No evidence that any handshake byte sets the bitrate, quality or frame rate.** The 40-byte body
behaves as a constant subscription header across every public implementation and device family;
the stream the goggles send is fixed by their encoder (observed 1080p H.264, a ~56 fps ceiling,
bitrate varying with link conditions around 5–8 Mbps). A `--bitrate` option for this receiver would
have nothing to set through this handshake — unless a future experiment varying one body byte
proves otherwise (see below; nobody has published one).

## What could not be confirmed

- The meaning of bytes [10:48]: no public source decodes them (dji_protocol says "unknown"); the
  MTU/offset readings above are inference from the values, not from a document.
- Whether any single byte changes the stream when varied: no published capture at two quality
  settings, no published single-byte experiment.
- What the goggles' "encode mode" is and where it is set: gogglecast names it; no source documents
  the setting.
- Firmware dependence: gogglecast derived its constants from one unit on one firmware and warns
  "A firmware update can invalidate any of it." Whether the body is identical on other Goggles 3
  firmware versions is unconfirmed.
- Whether session id 0 or 65535 is valid: gogglecast avoids both (`randint(1, 0xFFFE)`) after its
  fixed-session bug; our `live_protocol.py` draws `randrange(1 << 16)`, which includes them.
  Unconfirmed whether the goggles care — a possible small hardening, not tested here.
- The N3: dji_protocol treats it as a USB mobile/MFI device; whether its OTG/RNDIS path uses the
  same handshake is out of scope and unconfirmed.

## Findings

| # | Finding | Source |
|---|---------|--------|
| 1 | The 40-byte handshake body is a constant in every public implementation (goggle-3-liveview C and C#, gogglecast) and in a different device family's capture (dji_protocol, Mavic Pro) | the three sources above |
| 2 | Only the session id and the XOR checksum vary; no implementation derives any byte from a quality setting | goggle-3-liveview main.c / LiveProtocol.cs; gogglecast design.md |
| 3 | The protocol has no bitrate/quality/fps field and no negotiation; the only attempted control (a DUML I-frame request) is non-functional | gogglecast design.md |
| 4 | The stream is fixed by the goggles: 1080p H.264 L5.2, ~56 fps ceiling; the variation measured is link/RF, not a setting | gogglecast parity-results.md |
| 5 | Bytes [10:48] are undocumented everywhere; they look like framing constants (1472 = MTU−28, 20 = payload offset), unconfirmed | dji_protocol udp_protocol.md + inference |
| 6 | A `--bitrate` option has nothing to set through this handshake today | conclusion above |