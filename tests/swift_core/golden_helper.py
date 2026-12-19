"""Records how eyepiece-pc/ starts the Windows capture helper and reads what it writes. The Swift tests of windows-app/ feed
the same input and must do the same.

    python3 tests/swift_core/golden_helper.py

Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import json
import random
import struct
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(REPO / 'eyepiece-pc'), str(REPO / 'orchestrator')]

import autotune  # noqa: E402
import flvdemux  # noqa: E402
import native_sender  # noqa: E402

OUT = REPO / 'windows-app' / 'Tests' / 'GogglesWindowsTests' / 'Golden'


def command(fps, mbit):
    return dict(fps=fps, mbit=mbit, arguments=native_sender.native_command(
        'helper', 0, fps, mbit, 0, control=True, stats_ms=native_sender.STATS_MS,
        chroma_shift=native_sender.chroma_shift('goggles3', env={}), key_ms=native_sender.NATIVE_KEY_SAFETY_MS)[1:])


def records(seed):
    """A stream in pieces of any size; sometimes one that is damaged."""
    r = random.Random(seed)
    stream = b''
    for _ in range(12):
        if r.random() < 0.2:
            stream += struct.pack('<4sIBQ', b'SGLV', 16, 0, 5) + bytes(16)
        body = bytes(r.randrange(256) for _ in range(r.choice((0, 1, 40, 300))))
        stream += struct.pack('<4sIBQ', b'SGLF', len(body), r.choice((0, 1, 2, 3)), r.randrange(1 << 40)) + body
    if seed % 4 == 3:
        stream += r.choice((b'SGLX' + bytes(13), struct.pack('<4sIBQ', b'SGLF', (8 << 20) + 1, 0, 0)))
    demuxer, steps = flvdemux.NativeDemuxer(), []
    while stream:
        piece, stream = stream[:(n := r.randrange(1, 400))], stream[n:]
        try:
            got = [[data.hex(), key] for data, key in demuxer.feed(piece)]
        except ValueError:
            steps.append([piece.hex(), None])
            break
        steps.append([piece.hex(), got])
    return steps


def lines(seed):
    r = random.Random(seed)
    helper, steps, t, busy = native_sender.HelperLines(), [], 0, 0
    for _ in range(60):
        if r.random() < 0.6:
            passed = r.choice((1_000_000, 1_003_000))
            t, busy = t + passed, busy + int(passed * r.choice((0.1, 0.5, 0.849, 0.85, 0.9, 1.1)))
            line = 'STAT t=%d out=%d screen=3 repeats=0 skipped=0 busy=%d' % (t, t // 10000, busy)
        else:
            line = r.choice((
                'sgl-capture-win: capture output 0 of NVIDIA, 3840x2160 -> 1920x1080, nvenc, 100 fps cap, 30.0 Mbit/s, '
                'keyint 0, ref every 1, screen %d Hz, colour shift 2.25,0.5' % r.choice((0, 60, 144)),
                'sgl-capture-win: screen now 75 Hz (was 60 Hz)', 'sgl-capture-win: something else',
                'RESULT out 15.7 fps | busy 4 % | encoder nvenc'))
        helper.line(line.encode())
        screen = helper.take_screen()
        kept_up = None
        if r.random() < 0.4:
            window = helper.window()
            kept_up = window is None or window['busy'] < autotune.STEP_BUSY_FRAC
        steps.append([line, None if screen is None else native_sender.fresh_fps(100, (0, 0, screen[0])), kept_up])
    return steps


def documents():
    return {'helper.json': dict(command=[command(100, 30), command(50, 22.5)], records=[records(i) for i in range(12)],
                                lines=[lines(i) for i in range(12)])}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, document in documents().items():
        parts = ['"%s":[\n%s\n]' % (k, ',\n'.join(json.dumps(c, ensure_ascii=False, separators=(',', ':')) for c in v))
                 for k, v in document.items()]
        (OUT / name).write_text('{%s}\n' % ',\n'.join(parts), encoding='utf-8')
        print('wrote', (OUT / name).relative_to(REPO), (OUT / name).stat().st_size // 1024, 'KB')


if __name__ == '__main__':
    main()
