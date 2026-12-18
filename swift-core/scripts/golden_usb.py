"""Records the USB traffic of orchestrator/goggles_usb.py with simulated goggles: every open, read, write and
wait, with its answer. The Swift tests play the answers back and must do the same, in the same order.

    python3 swift-core/scripts/golden_usb.py

No goggles and no USB. Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'orchestrator'))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import duml  # noqa: E402
import goggles_usb  # noqa: E402
from golden_protocol import reply  # noqa: E402

OUT = REPO / 'swift-core' / 'Tests' / 'GogglesUSBTests' / 'Golden'
XML = '<dji><device id="{}"><firmware formal="01.00.1400"/></device></dji>'


class Tape:
    def __init__(self):
        self.now, self.ops = 100.0, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds
        self.ops.append(['sleep', seconds])


class Link:
    """Simulated goggles behind one interface. `answers`: packet kind -> bytes, or an exception to raise."""
    bus_proven = True

    def __init__(self, tape, iface, answers, busy=False, stale=(), gone_after_enable=True):
        self.tape, self.iface, self.answers, self.busy = tape, iface, answers, busy
        self.label, self.ep_out, self.ep_in = 'interface %d' % iface, 4, 0x85
        self.queue, self.gone, self.gone_after_enable = list(stale), False, gone_after_enable

    def note(self, op, *rest):
        self.tape.ops.append([op, self.iface, *rest])

    def open(self):
        self.note('open', 'busy' if self.busy else 'ok')
        if self.busy:
            raise goggles_usb.UsbBusy('in use')

    def close(self):
        self.note('close')

    def write(self, data, timeout_ms=500):
        kind = duml.pkt_kind(data)
        answer = self.answers.get(kind)
        result = 'gone' if answer is goggles_usb.UsbGone else 'timeout' if answer is goggles_usb.UsbTimeout else 'ok'
        self.note('write', data.hex(), timeout_ms, result)
        if result != 'ok':
            raise answer('x')
        if kind == (7, 0x64) and self.gone_after_enable:
            self.gone = True
        if isinstance(answer, list):
            answer = answer.pop(0) if answer else None
        if answer:
            self.queue.append(answer)

    def read(self, length=65536, timeout_ms=300):
        if self.queue:
            data = self.queue.pop(0)
        elif self.gone:
            self.note('read', timeout_ms, 'gone')
            raise goggles_usb.UsbGone('x')
        else:
            data = b''
            self.tape.now += timeout_ms / 1000
        self.note('read', timeout_ms, data.hex())
        return data


def scenarios():
    good = reply(XML.format('E3T ZV902'), 1000)
    half = len(good) // 2
    piece, gone, late = (0, 0x4F), goggles_usb.UsbGone, goggles_usb.UsbTimeout
    identity = duml.IDENTITY_KIND
    return {
        'answers': dict(known=True, links=[dict(answers={piece: good})]),
        'answers_in_two_parts': dict(known=True, links=[dict(answers={piece: [good[:half], None, good[half:]]})]),
        'old_data_first': dict(known=True, links=[dict(answers={piece: good}, stale=[b'old', b'older'])]),
        'silent': dict(known=True, links=[dict(answers={})]),
        'second_interface_answers': dict(known=True, links=[dict(answers={}), dict(answers={piece: good})]),
        'one_busy': dict(known=True, links=[dict(answers={}, busy=True), dict(answers={piece: good})]),
        'all_busy': dict(known=True, links=[dict(answers={}, busy=True)]),
        'gone_at_the_handshake': dict(known=True, links=[dict(answers={(0, 0x51): gone})]),
        'handshake_write_times_out': dict(known=True, links=[dict(answers={(0, 0x32): late})]),
        'does_not_switch': dict(known=True, links=[dict(answers={piece: good}, gone_after_enable=False)]),
        'gone_at_the_switch': dict(known=True, links=[dict(answers={piece: good, (7, 0x64): gone})]),
        'switch_write_times_out': dict(known=True, links=[dict(answers={piece: good, (7, 0x64): late})]),
        'unknown_says_goggles3': dict(known=False, links=[dict(answers={identity: reply('E3T ZV902'), piece: good})]),
        'unknown_says_integra': dict(known=False, links=[dict(answers={identity: reply('E3T ZV901')})]),
        'unknown_says_nothing': dict(known=False, links=[dict(answers={})]),
        'unknown_write_times_out': dict(known=False, links=[dict(answers={identity: late})]),
    }


def record(setup, action):
    tape = Tape()
    goggles_usb.time = tape
    links = [Link(tape, 4 - i, **options) for i, options in enumerate(setup['links'])]
    for link in links:
        link.model_code = 'zv902' if setup['known'] else None
    goggles = goggles_usb.Goggles(links)
    result = []
    for step in action:
        try:
            if step == 'detect':
                info = goggles.detect()
                result.append('refused ' + info['device_id'] if info.get('refused') else
                              '%s %s' % (info['device_id'], info['firmware']) if info.get('handshake_ok') else 'silent')
            else:
                result.append('switched' if goggles.enable(log=lambda line: None) else 'not switched')
        except goggles_usb.UsbBusy:
            result.append('busy')
        except RuntimeError:        # enable(): no link answered as Goggles 3
            result.append('not switched')
    return dict(known=setup['known'], steps=list(action), result=result, ops=tape.ops,
                interfaces=[link.iface for link in links])


def documents():
    import time
    try:
        return {'usb.json': {'%s/%s' % (name, '+'.join(action)): record(setup, action)
                             for action in (('detect',), ('enable',), ('detect', 'enable'))
                             for name, setup in scenarios().items()}}
    finally:
        goggles_usb.time = time


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, document in documents().items():
        (OUT / name).write_text(json.dumps(document, ensure_ascii=False, sort_keys=True, separators=(',', ':'))
                                .replace('},"', '},\n"') + '\n', encoding='utf-8')
        print('wrote', (OUT / name).relative_to(REPO))


if __name__ == '__main__':
    main()
