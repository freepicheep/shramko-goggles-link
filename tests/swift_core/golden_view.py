"""Writes where the Python looks for a head pose and what it shows there, for the Swift tests to compare with.

    python3 tests/swift_core/golden_view.py

Needs numpy. No goggles, no film, no window. Run it again after a change to eyepiece-pc/vr360/ or world_screen.py;
tests/test_swift_core_golden.py fails while the committed files are out of date.
Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import json
import math
import random
import sys
import types
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'eyepiece-pc'))

from vr360 import decode, player, view_math as vm  # noqa: E402

OUT = REPO / 'swift-core' / 'Tests' / 'GogglesViewTests' / 'Golden'
W, H = 1920, 1080


def rounded(values, digits=6):
    """The last digits differ between systems."""
    return None if values is None else [round(float(v), digits) + 0.0 for v in values]


def heads():
    """Poses every 10 ms: looking around, one straight down and past it, one with a hole, one that is no number."""
    rng = random.Random(360)
    runs = {}
    runs['turn'] = [(i * 10000, 170 + i * 1.3, 10 * math.sin(i / 9), 3 * math.cos(i / 7)) for i in range(60)]
    runs['still'] = [(i * 10000, 40 + rng.uniform(-.02, .02), rng.uniform(-.02, .02), 0) for i in range(30)]
    runs['down'] = []
    for i in range(80):
        r = vm.rotation_matrix(25 + i * 0.4, 0, 2)
        bend = math.radians(-i * 1.47)      # never exactly straight down, where the angles are a matter of rounding
        x = ((1, 0, 0), (0, math.cos(bend), math.sin(bend)), (0, -math.sin(bend), math.cos(bend)))
        runs['down'].append((i * 10000, *vm.rotation_angles(vm._mul(r, x))))
    runs['starts_down'] = [(i * 10000, 10 + i, min(0, -80 + i), 0) for i in range(60)]
    runs['hole'] = [(i * 10000 + (400000 if i > 20 else 0), i * 2.0, 0, 0) for i in range(40)]
    runs['repeats'] = [((i // 2) * 10000, i * 1.0, 1, 1) for i in range(30)]
    return runs


def followed(poses, predict_ms, recenter_at):
    """The player's own steps, without its window, film and threads."""
    p = object.__new__(player.Player360)
    p.predict_ms = predict_ms
    p._predictor, p._predictor_raw = player.PosePredictor(), player.PosePredictor()
    p._recenter, p._raw_last, p._last_pose, p._residual, p._fade, p._last_pose_t = vm.Recenter(), None, None, None, 1.0, None
    p._pose_rx = []
    views = []
    for i, (t, yaw, pitch, roll) in enumerate(poses):
        now = t / 1e6 + 1
        if i == recenter_at:
            p.recenter()
        p._take_pose(dict(t_dev_us=t, yaw=yaw, pitch=pitch, roll=roll), now, now)
        # right away, a little later, and when the pose has become old
        views.append([rounded(p._view_pose(now + wait), 4) for wait in (0, 0.004, 0.2)])
    return views


def view_cases():
    runs = []
    for name, poses in heads().items():
        # what the goggles send is a 32-bit number
        poses = [(t, *(float(f'{v:.4f}') for v in angles)) for t, *angles in poses]
        for predict_ms, recenter_at in ((0, None), (50, None), (50, 25)):
            runs.append(dict(name=name, predict_ms=predict_ms, recenter_at=recenter_at, poses=[list(p) for p in poses],
                             views=followed(poses, predict_ms, recenter_at)))
    return dict(runs=runs)


def film_cases():
    rng = random.Random(1)
    points = []
    for mode in (vm.MODE_360, vm.MODE_180):
        for stereo in (vm.STEREO_NONE, vm.STEREO_SBS, vm.STEREO_TB):
            for _ in range(40):
                x, y, fov = rng.uniform(0, W), rng.uniform(0, H), rng.choice((30, 60, 110))
                pose = [round(rng.uniform(-180, 180), 2), round(rng.uniform(-90, 90), 2), round(rng.uniform(-40, 40), 2)]
                uv = vm.sample_uv(x, y, W, H, fov, pose, mode, stereo)
                points.append(dict(half=mode == vm.MODE_180, stereo=stereo, x=x, y=y, across=fov, pose=pose, uv=rounded(uv)))
    names = ['Dive_180_LR.mp4', 'city.mp4', 'VR180-tb.mov', 'trip 3dv x.m4v', 'shelf.mp4', 'a_cube_b.mp4', 'x.eac.mp4', 'GS01.360',
             'VID.INSV', 'flr.mp4', 'one_OU.mp4', 'both_lr_tb.mp4', '180x180.mp4', 'fisheye.mp4', '.mp4', 'low.lrv', 'noext', '1180.mp4']
    files = []
    for name in names:
        refused, stereo, half = decode.name_layout(name)
        files.append(dict(name=name, refused=refused, stereo=stereo or 'none', half=half))
    return dict(points=points, files=files)


def world_screen():
    sys.modules.setdefault('cv2', types.ModuleType('cv2'))      # only draws the picture, which is not asked for here
    import world_screen as module
    return module


def space_cases():
    ws = world_screen()
    cases = []
    for size, curve, shape in ((52, 0.1, (2560, 1440)), (52, 0, (2560, 1600)), (100, 1, (1920, 1080)), (30, 0.5, (1000, 2000))):
        for pose in ((0, 0, 0), (12, -5, 3), (-40, 20, -10), (95, 0, 0), (180, 0, 0)):
            screen = ws.WorldScreen(W, H, size=size, curve=curve, predict_ms=0)
            centre = dict(yaw=10.0, pitch=-4.0, roll=1.0)
            screen._grid(centre, *shape)
            u, v = screen._grid(dict(yaw=10.0 + pose[0], pitch=-4.0 + pose[1], roll=1.0 + pose[2]), *shape)
            cells = []
            for row in range(0, ws.GRID_H, 22):
                for column in range(0, ws.GRID_W, 29):
                    # the middle of the output pixel; the place on the screen as a share of it
                    x, y = column * (W - 1) / (ws.GRID_W - 1) + 0.5, row * (H - 1) / (ws.GRID_H - 1) + 0.5
                    s, t = (float(u[row, column]) + 0.5) / shape[0], (float(v[row, column]) + 0.5) / shape[1]
                    cells.append([round(x, 6), round(y, 6)] + ([round(s, 4), round(t, 4)] if 0 <= s <= 1 and 0 <= t <= 1 else []))
            cases.append(dict(size=size, curve=curve, shape=shape[0] / shape[1], turn=list(pose), cells=cells))
    return dict(cases=cases)


def documents():
    return {'view.json': view_cases(), 'film.json': film_cases(), 'space.json': space_cases()}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, document in documents().items():
        (OUT / name).write_text(json.dumps(document, ensure_ascii=False, sort_keys=True) + '\n', encoding='utf-8')
        print('wrote', (OUT / name).relative_to(REPO))


if __name__ == '__main__':
    main()
