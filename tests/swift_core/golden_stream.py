"""Records the sender's rules from eyepiece-pc/ on random input: which picture goes out (FreshQueue, as the Windows capture
helper uses it), the steps in quality (StepPolicy, for a Mac and for that helper), the pause for heat and the dimming. The Swift tests
feed the same input and must decide the same.

    python3 tests/swift_core/golden_stream.py

Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import json
import random
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(REPO / 'eyepiece-pc'), str(REPO / 'orchestrator')]

import autotune  # noqa: E402
import eyepiece_pc  # noqa: E402
import health  # noqa: E402

OUT = REPO / 'swift-core' / 'Tests' / 'GogglesStreamTests' / 'Golden'


def queue_case(seed):
    r = random.Random(seed)
    fps = r.choice((50, 100))
    now = 10.0
    q = eyepiece_pc.FreshQueue(fps, 1, clock=lambda: now)
    asks = [0]

    def ask():
        asks[0] += 1
    q.on_need_idr, q.ask_again_s, q.send_late_if_alone = ask, 1.0, True
    steps, n = [], 0
    slow = r.choice((0.2, 1.5, 4.0))        # how far the sender falls behind
    for _ in range(400):
        now = round(now + r.random() * slow * 2 / fps + (2.5 if r.random() < 0.01 else 0), 6)
        kind = r.choices(('put', 'pick', 'hold', 'asked'), (10, 10, 0.2, 0.1))[0]
        if kind == 'put':
            for _ in range(r.choice((1, 1, 1, 2, 4))):
                key = r.random() < 0.03
                q.put(n, key)
                steps.append(['put', now, n, key])
                n += 1
            continue
        if kind == 'hold':
            q.wait_for_key(now, held=True)
        elif kind == 'asked':
            q.asked(now)
        got = q.pick(now) if kind == 'pick' else None
        steps.append([kind, now, got[0] if got else -1, q.need_restart(now), q.dropped, q.held, asks[0]])
    return dict(fps=fps, steps=steps)


def policy_case(seed, screen=False):
    """`screen`: a source that follows the screen, so its rate jumps about, and says itself how busy it was."""
    r = random.Random(seed)
    fps, mbit = r.choice((50, 100)), r.choice((30.0, 50.0))
    now = 10.0
    encoder = 'native' if screen else 'h264_videotoolbox'
    p = autotune.StepPolicy(fps, mbit, encoder=encoder, temps=dict, clock=lambda: now)
    p.session_start('desktop')
    cur, late, over, out, share = (fps, mbit), 0, 0, [], 1.0
    confirmed, load = False, 0.3
    for i in range(400):
        now = round(now + 3.0, 3)
        if not confirmed and i == 2:
            confirmed = True
            p.picture_confirmed()
        if r.random() < 0.06:
            share = r.choice((1.0, 1.0, 0.99, 0.9, 0.7, 0.4))
        late += r.choice((0, 3)) if share < 1 and r.random() < 0.3 else 0
        paused = r.random() < 0.01
        big = r.random() < 0.003
        stats = dict(sent_prev=i, send_fps=round(cur[0] * share, 2), stale_dropped=late, paused=paused,
                     capture='avfoundation', encoder=encoder, idr_over_cap=over)
        kept_up = None
        if screen:
            if r.random() < 0.06:
                load = r.choice((0.1, 0.3, 0.84, 0.85, 0.97, None))
            stats.update(capture='native', capture_on_change=True, helper_busy=load)
            kept_up = load is None or load < autotune.STEP_BUSY_FRAC
        if big:
            over += 1
            stats['idr_over_cap'] = over
        got = p.down(stats, *cur)
        if got is None and not big:
            got = p.up(stats, *cur)
        step = None
        if got:
            cur, late = (got[0], got[1]), 0         # a new encoder counts from 0
            why = re.sub(r' -> \d+ fps [\d.]+ Mbit/s$', '', got[2].partition(': ')[2])
            step = [got[0], round(got[1], 6), '' if big else why.replace(', GPU no reading', '')]
        out.append([now, i == 2, stats['send_fps'], stats['stale_dropped'], paused, big, step] + ([kept_up] if screen else []))
    return dict(fps=fps, mbit=mbit, steps=out)


def health_case(seed):
    r = random.Random(seed)
    said, state = [], ['ok', '']
    m = health.HealthMonitor(lambda: dict(state=state[0], why=state[1]), log=said.append)
    now, steps = 10.0, []
    for _ in range(200):
        now += r.choice((10, 10, 10, 30))
        if r.random() < 0.3:
            state[:] = [r.choice(('ok', 'ok', 'ok', 'warn', 'stop', 'unknown')), r.choice(('', '71.0 C'))]
        said.clear()
        m.poll(now)
        steps.append([now, state[0], state[1], m.paused, said[0] if said else None])
    return steps


def dim_case(seed):
    r = random.Random(seed)
    said = []
    minutes = r.choice((0, 0.5, 2))
    w = health.IdleWatch(minutes, clock=lambda: 0.0, log=said.append)
    now, level, steps = 10.0, 50, []
    for _ in range(400):
        now += r.choice((1, 1, 1, 1, 2, 7 if r.random() < 0.1 else 1))
        seen = None
        if r.random() < 0.95:
            level = max(0, min(255, level + (r.choice((1, -1, 4, 15, -15)) if r.random() < 0.03 else 0)))
            seen = level
            w.thumb(bytes([20, level, 200]), now)
        said.clear()
        w.poll(now)
        steps.append([now, seen, w.paused, said[0] if said else None])
    return dict(minutes=minutes, steps=steps)


def documents():
    return {'stream.json': dict(queue=[queue_case(i) for i in range(16)], policy=[policy_case(i) for i in range(24)],
                                policy_screen=[policy_case(i, screen=True) for i in range(24)],
                                health=[health_case(i) for i in range(6)], dim=[dim_case(i) for i in range(6)])}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, document in documents().items():
        parts = ['"%s":[\n%s\n]' % (k, ',\n'.join(json.dumps(c, ensure_ascii=False, separators=(',', ':')) for c in v))
                 for k, v in document.items()]
        (OUT / name).write_text('{%s}\n' % ',\n'.join(parts), encoding='utf-8')
        print('wrote', (OUT / name).relative_to(REPO), (OUT / name).stat().st_size // 1024, 'KB')


if __name__ == '__main__':
    main()
