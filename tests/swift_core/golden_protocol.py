"""Writes what the Python protocol modules produce, for the Swift tests to compare with, byte for byte.

    python3 tests/swift_core/golden_protocol.py

No goggles, no USB, no adb. Run it again after a change to duml.py, device_profiles.py or ep_protocol.py;
tests/test_swift_core_golden.py fails while the committed files are out of date.
Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import json
import random
import struct
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
for folder in ('orchestrator', 'eyepiece-pc'):
    sys.path.insert(0, str(REPO / folder))

import device_profiles  # noqa: E402
import duml  # noqa: E402
import ep_protocol as ep  # noqa: E402
import goggles_usb  # noqa: E402
import hand_over  # noqa: E402
from types import SimpleNamespace  # noqa: E402

OUT = REPO / 'swift-core' / 'Tests' / 'GogglesProtocolTests' / 'Golden'


def reply(text, chunk=200):
    """A device answer: `text` split over several DUML frames, as the goggles send it."""
    raw = text.encode()
    return b''.join(duml.make_pkt(0x2A, 0, 0x4F, raw[i:i + chunk], 0xC0, i) for i in range(0, len(raw), chunk))


def duml_cases():
    rng = random.Random(1)
    plan = duml.enable_plan()
    blobs = [reply('<dji><device id="E3T ZV902"><firmware formal="01.00.1400"/></device></dji>', 1000), b'',
             reply('<dji><device id="wm902"/><release version=" 01.00.1600 "/></dji>', 1000),
             reply('E3T ZV901'), reply('E3T ZV900 and ZV902'), b'noise' + reply('E3T ZV902') + b'\x55\xff\x07',
             b'plain id="e3t_zv902" text', reply('<a id="" formal=""/>'), b'\x55\x03\x04\x00' * 4, b'id="unfinished']
    blobs += [bytes(rng.choice((0x55, 4, 13, 0, 34, 105)) for _ in range(60)) for _ in range(40)]
    blobs += [bytes(rng.randrange(256) for _ in range(n)) + reply('id="zv902" version="1"') for n in range(12)]
    return dict(
        handshake=[p.hex() for p in plan['handshake']], service_mode=plan['enable'].hex(),
        identity=duml.identity_pkt().hex(), endpoints=[[p.ep_out, p.ep_in | 0x80] for p in plan['ports']],
        replies=[dict(data=b.hex(), body=duml.reassemble(b).hex(), version=duml.parse_version(b),
                      model=duml.parse_identity(b)) for b in blobs],
        strict_identities=[dict(data=b.hex(), goggles3=hand_over.says_goggles3(b, 0x2700)) for b in identity_replies()])


def identity_replies():
    """Answers to the identity request 0x2700 of a device whose USB name says no model: only the first few count."""
    def answer(text=b'E3T ZV902', status=b'\x00', dst=0x2A, seq=0x2700, ack=0x80, sender=0x3C, cmd=(0, 0xFF)):
        return duml.make_pkt(dst, *cmd, status + text, ack, seq, sender=sender)
    good = answer()
    yield from (good, answer(ack=0xC0), answer(b'E3T ZV902 V1.0'), answer(b'E3T ZV902\x00ZV901'), b'\x55noise' + good + b'\x55',
                answer(seq=1) + good, answer(b'E3T ZV901') + good, good + answer(b'E3T ZV901'))
    yield from (b'', b'E3T ZV902', good[:-1], good[:-1] + bytes([good[-1] ^ 1]), good[:3] + bytes([good[3] ^ 1]) + good[4:],
                answer(b'e3t zv902'), answer(b'E3T ZV9021'), answer(b' E3T ZV902'), answer(b'E3T ZV902 ZV901'), answer(b'E3T ZV900'),
                answer(status=b'\x01'), answer(status=b'', text=b''), answer(dst=0x0A), answer(seq=0x2701), answer(ack=0x40),
                answer(sender=0x1C), answer(cmd=(0, 0xFE)), answer(b'WM902'))


def profile_cases():
    ids = [None, '', 'e3t_zv902', 'E3T ZV901', 'zv900', 'zv300x', 'zv902 zv901', 'zv903', 'wm902']
    names = [None, '', 'Goggles3-753XN9N702FSPF', 'goggles 3', 'DJI_Goggles_3-x', 'Goggles30-1', 'Goggles2-1', 'e3t-1',
             'Integra-1', 'Goggles N3-1', 'goggles30goggles3-1', 'x-goggles3', 'DJI Goggles Integra', 'goggles20']
    layouts = [{}, {0: 'rndis', 2: 'storage'}, {0: 'serial', 2: 'adb'}, {2: 'storage'}, {3: 'bulk', 4: 'bulk'}]
    usb = [dict(name=n, tags={str(k): v for k, v in t.items()}, result=device_profiles.classify_usb(n, t))
           for n in names for t in layouts]
    classes = [(0xE0, 1, 3), (2, 2, 0xFF), (0xEF, 4, 1), (8, 6, 0x50), (0xFF, 0x42, 1), (0xFF, 0x42, 2), (2, 2, 1),
               (0x0A, 0, 0), (0xFF, 0xFF, 0), (0xFF, 0x54, 0)]
    return dict(
        ids=[dict(id=i, code=device_profiles.code_of(i)) for i in ids], usb=usb,
        profiles={c: dict(name=p.name, why=p.why, service_mode=p.service_mode_allowed)
                  for c, p in device_profiles.PROFILES.items()},
        interfaces=[[*c, goggles_usb._desc_tag(SimpleNamespace(
            bInterfaceClass=c[0], bInterfaceSubClass=c[1], bInterfaceProtocol=c[2]))] for c in classes])


def eyepiece_cases():
    au = bytes(range(256)) * 3
    incoming = b''.join([
        b'garbage E', ep.header(ep.EP_POSE, 24) + struct.pack('<QfffBBH', 123456789012, 1.5, -2.25, 359.75, 1, 2, 0),
        ep.header(ep.EP_PONG, 16) + struct.pack('<QQ', 5, 2**63 + 1),
        ep.header(ep.EP_PONG, 20) + struct.pack('<QQI', 6, 7, 8),
        ep.header(ep.EP_LOG, 9) + 'größe\n\n'.encode(), b'EEP',
        ep.header(ep.EP_FRAME, 40) + struct.pack('<QQQIIII', 1, 2, 3, 4, 5, 6, 7),
        ep.header(ep.EP_INFO, 12) + struct.pack('<IHHBBH', 1, 1920, 1080, 2, 1, 15),
        ep.header(ep.EP_CREDIT, 16) + bytes(16), ep.header(ep.EP_LOG, 0)])
    events = []
    for kind, _flags, p in ep.Reader().feed(incoming):
        parse = {ep.EP_POSE: ep.parse_pose, ep.EP_PONG: ep.parse_pong, ep.EP_FRAME: ep.parse_frame,
                 ep.EP_INFO: ep.parse_info}.get(kind)
        events.append(dict(type=kind, text=p.decode()) if kind == ep.EP_LOG else
                      dict(type=kind, **{k: str(v) for k, v in (parse(p) if parse else {}).items()}))
    return dict(
        stream=ep.stream_msg(1920, 1080, 100).hex(), ping=ep.ping_msg(2**40 + 3).hex(),
        head_tracking=ep.ctrl_msg(ep.EP_OP_HEADTRACK, 1).hex(), recenter=ep.ctrl_msg(ep.EP_OP_RECENTER).hex(),
        quit=ep.ctrl_msg(ep.EP_OP_QUIT).hex(), access_unit=au.hex(),
        key=ep.video_msg(au, 2**33 + 1, True).hex(), delta=ep.video_msg(b'\x00\x00\x01\x41', 9, False).hex(),
        incoming=incoming.hex(), events=events)


def documents():
    return {'duml.json': duml_cases(), 'profiles.json': profile_cases(), 'eyepiece.json': eyepiece_cases()}


def text_of(document):
    return json.dumps(document, indent=1, ensure_ascii=False, sort_keys=True) + '\n'


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, document in documents().items():
        (OUT / name).write_text(text_of(document), encoding='utf-8')
        print('wrote', (OUT / name).relative_to(REPO))


if __name__ == '__main__':
    main()
