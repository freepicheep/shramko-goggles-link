"""Records what orchestrator/deploy_goggles3.py does on simulated goggles: every command with its time limit and
answer, every wait, every line it logs and how it ends. The Swift tests play the answers back and must do the same,
in the same order. Among the recordings: a Stop, a lost connection and silent goggles at every single step.

    python3 swift-core/scripts/golden_deploy.py          (needs pytest, for the simulated goggles of tests/)

No goggles, no USB, no adb. Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import hashlib
import json
import os
import re
import sys
import time as real_time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
for folder in ('orchestrator', 'eyepiece-pc', 'tests'):
    sys.path.insert(0, str(REPO / folder))

import deploy_goggles3 as dg  # noqa: E402
import tg_coexist  # noqa: E402
from test_fix_tmp_order import ADDR, DUMP_START, LS, Unit, dump_with, fresh  # noqa: E402
from test_fix_tmp_order_r3 import Cached  # noqa: E402

OUT = REPO / 'swift-core' / 'Tests' / 'GogglesDeployTests' / 'Golden'
DIST = OUT / 'receiver-files'
COMMAND_S = 0.05            # what one command takes on the simulated clock
LOST = "error: no device with transport id '7'\n"
LOADER = r'echo loader='
ENV_KEYS = ('SHRAMKO_SELINUX_SCAN', 'SHRAMKO_RX_METRICS', 'SHRAMKO_HEALTH_STOP_C')


def write_dist():
    """Small stand-ins for the receiver files, so the recordings do not change with every build of them."""
    DIST.mkdir(parents=True, exist_ok=True)
    sums = []
    for i, name in enumerate(dg.PAYLOAD):
        data = ('stand-in for %s\n' % name).encode() * (1 + i)
        (DIST / name).write_bytes(data)
        sums.append('%s  %s\n' % (hashlib.sha256(data).hexdigest(), name))
    (DIST / 'SHA256SUMS.txt').write_text(''.join(sums), encoding='utf-8')


class Tape:
    """The simulated clock, the recording, and the fault to inject at one step."""

    def __init__(self, fault=None, at=None):
        self.now, self.ops, self.fault, self.at = 100.0, [], fault, at

    def monotonic(self):
        return self.now

    time = monotonic

    def step(self, op):
        """Called before each step. Raises the Stop here; returns an answer that replaces the goggles' one."""
        here = len(self.ops)
        if self.fault == 'stop' and here == self.at:
            self.ops.append(['stop', *op])
            raise KeyboardInterrupt
        if op[0] != 'sleep' and self.fault in ('lost', 'silent') and here >= self.at:
            return LOST if self.fault == 'lost' else ''
        return None

    def sleep(self, seconds):
        self.step(['sleep', seconds])
        self.ops.append(['sleep', seconds])
        self.now += seconds


class Recorder:
    """Stands where deploy's Adb stands and passes everything on to the simulated goggles."""

    def __init__(self, unit, tape, dump):
        self.unit, self.tape, self.dump = unit, tape, dump

    def _do(self, op, body):
        answer = self.tape.step(op)
        self.tape.now += COMMAND_S
        if answer is None:
            answer = body()
        self.tape.ops.append([*op, answer])
        return answer

    def shell(self, cmd, check=False, timeout=60):
        assert not check
        return self._do(['run', cmd, round(timeout, 3)], lambda: self.unit.shell(cmd, timeout=timeout))

    def exec_out(self, cmd, timeout=120):
        name = self._do(['read', cmd, round(timeout, 3)], lambda: self.unit.exec_out(cmd) and self.dump or '')
        return b'' if name in ('', LOST) else self.unit.dump

    def _transfer(self, op, body):
        def run():
            try:
                body()
                return ''
            except RuntimeError as e:
                return str(e)
        why = self._do(op, run)
        if why:
            raise RuntimeError(why)

    def push(self, local, remote):
        self._transfer(['push', Path(local).name, remote],
                       lambda: self.unit.push(local, remote))

    def forward(self, port):
        self._transfer(['forward', port], lambda: self.unit.forward(port))


class Sim(Unit):
    """Unit with some answers replaced. over: [(regex, answer or callable(sim, match) -> str or None)]."""

    def __init__(self, over=(), **kw):
        attributes = kw.pop('set', {})
        ui = kw.pop('ui', None)
        kw.setdefault('closed', False)
        super().__init__(**kw)
        self.over, self.n = list(over), {}
        if ui:
            self.ui.update(ui)
        for key, value in attributes.items():
            setattr(self, key, value)

    def shell(self, cmd, check=False, timeout=60):
        for rx, answer in self.over:
            m = re.search(rx, cmd)
            if m:
                self.n[rx] = self.n.get(rx, 0) + 1
                out = answer(self, self.n[rx]) if callable(answer) else answer
                if out is not None:
                    return out
        return super().shell(cmd, check=check, timeout=timeout)

    def push(self, local, remote):
        for rx, answer in self.over:
            if re.search(rx, 'push ' + remote):
                raise RuntimeError(answer)
        super().push(local, remote)

    def forward(self, port):
        for rx, answer in self.over:
            if re.search(rx, 'forward'):
                raise RuntimeError(answer)


DUMPS = {'one': [0x100000], 'two': [0x100000, 0x200000], 'none': [], 'short': None}


def dump(name):
    return b'\0' * 1000 if DUMPS[name] is None else dump_with(DUMPS[name])


def analog(**kv):
    base = dict(t1=0, t1dir=0, locks_rc=0, analog_view='', p_boot='', p_tg='', bootmode=0)
    base.update(kv)
    end = base.pop('end', 'tg_check=done\n')
    raw = base.pop('raw', '')
    return ''.join('%s=%s\n' % i for i in base.items()) + raw + end


TG, MOUNT = r'^D=/data/tinkerglass', r'^mount$'
INJECT = '12:00:01 start dji_glasses with the loader\n'
PERMISSIVE = {ADDR + i: b for i, b in enumerate([0, 0, 0, 1])}


def units():
    """name -> (class, keyword arguments, name of the memory copy)."""
    unknown = dict(fw='09.09.9999', addr=DUMP_START + 0x100000)
    loader_never = (LOADER, '')
    return {
        'plain': (Sim, {}, ''),
        'mode_771': (Sim, dict(mode='771'), ''),
        'sticky_mode': (Sim, dict(over=[(r'^ls -ld /data/local/tmp 2>&1;', 'drwxrws--T 2 root root 4096 2026-12-01 10:00 '
                                         '/data/local/tmp\ntmp_write=ok\nEnforcing\n1\n')]), ''),
        'mode_unread': (Sim, dict(over=[(r'^ls -ld /data/local/tmp 2>&1;', 'tmp_write=ok\nEnforcing\n1\n')]), ''),
        'closed': (Sim, dict(closed=True), ''),
        'cached': (Cached, {}, ''),
        'files_there': (Sim, dict(vendor_files=True), ''),
        'files_stay': (Sim, dict(vendor_files=True, over=[(r'^ls -d /vendor/natartos', '/vendor/natartos\n'
                                                           '/data/local/tmp/eyepiece.log\n')]), ''),
        'closed_files_stay': (Sim, dict(closed=True, over=[(r'^ls -d /vendor/natartos', '/vendor/natartos\n')]), ''),
        # SELinux
        'unknown_firmware': (Sim, dict(**unknown), 'one'),
        'unknown_firmware_closed': (Sim, dict(closed=True, **unknown), 'one'),
        'iomem_readable': (Sim, dict(over=[(r'^cat /proc/iomem', '  00080000-002fffff : Kernel data\n')], **unknown), 'one'),
        'iomem_too_big': (Sim, dict(over=[(r'^cat /proc/iomem', '00080000-f02fffff : Kernel data\n')], **unknown), 'one'),
        'no_place': (Sim, dict(**unknown), 'none'),
        'two_places': (Sim, dict(**unknown), 'two'),
        'two_places_closed': (Sim, dict(closed=True, **unknown), 'two'),
        'short_copy': (Sim, dict(**unknown), 'short'),
        'wrong_bytes': (Sim, dict(set={'mem': {ADDR: 0, ADDR + 1: 1, ADDR + 2: 7, ADDR + 3: 1}}), ''),
        'bytes_say_permissive': (Sim, dict(set={'mem': dict(PERMISSIVE), 'selinux_addr': None}), ''),
        'bytes_unreadable': (Sim, dict(over=[(r'^busybox devmem \S+ 32', '')]), ''),
        'write_does_not_stick': (Sim, dict(set={'stuck': {ADDR + 1}}), ''),
        'write_does_not_stick_closed': (Sim, dict(closed=True, set={'stuck': {ADDR + 1}}), ''),
        'read_back_silent': (Sim, dict(over=[(r'^busybox devmem \S+ 8 2', '')]), ''),
        'kernel_sees_it_late': (Sim, dict(over=[(r'^getenforce 2>/dev/null', lambda s, n: 'Enforcing\n1\n' if n < 6
                                                 else None)]), ''),
        'kernel_never_sees_it': (Sim, dict(over=[(r'^getenforce 2>/dev/null', 'Enforcing\n1\n')]), ''),
        'silent_after_write': (Sim, dict(over=[(r'^getenforce 2>/dev/null', lambda s, n: None if n < 2 else '')]), ''),
        'permissive_already': (Sim, dict(set={'mem': dict(PERMISSIVE)}), ''),
        'permissive_already_unchecked': (Sim, dict(fw='09.09.9999', set={'mem': dict(PERMISSIVE)}), 'none'),
        'stays_permissive': (Sim, dict(set={'wd_stuck': True}), ''),
        'restore_unreadable': (Sim, dict(over=[(r'^busybox devmem \S+ 32', lambda s, n: None if n < 2 else '')]), ''),
        # the watchdog
        'watchdog_never_starts': (Sim, dict(set={'watchdog_fails': True}), ''),
        'watchdog_never_starts_closed': (Sim, dict(closed=True, set={'watchdog_fails': True}), ''),
        'watchdog_stuck_closed': (Sim, dict(closed=True, set={'wd_stuck': True}), ''),
        'watchdog_of_earlier_run': (Sim, dict(set={'watchdog': 'watching'}), ''),
        'watchdog_done': (Sim, dict(set={'watchdog': 'done'}), ''),
        'watchdog_acting_dead': (Sim, dict(set={'watchdog': 'acting'}, over=[(r'echo wd_check=done$', 'wd_check=done\n')]), ''),
        'watchdog_acting_alive': (Sim, dict(set={'watchdog': 'acting'}, over=[(r'^for p in .*echo wd_check=done$',
                                                                             'wd=44\nwd_check=done\n')]), ''),
        'blocked_before_restart': (Sim, dict(set={'watchdog': 'blocked'}), ''),
        'blocked_still': (Sim, dict(set={'watchdog': 'blocked', 'mem': dict(PERMISSIVE)}), ''),
        'group_inside': (Sim, dict(set={'wd_cgroup': '2:cpuacct:/uid_0/pid_5009\n'}), ''),
        'group_leaves_late': (Sim, dict(set={'wd_cgroup': ['2:cpu,cpuacct:/uid_0/pid_5\n'] * 4 + ['2:cpuacct:/\n']}), ''),
        'group_no_pid': (Sim, dict(set={'wd_cgroup': 'cg_nopid\n'}), ''),
        'group_timeout': (Sim, dict(set={'wd_cgroup': '2:cpuacct:/uid_0\n'},
                                    over=[(r'^busybox dd if=/dev/zero', 'adb timed out after 10 s')]), ''),
        # refused before anything
        'integra': (Sim, dict(set={'props': {'ro.product.device': 'e3t_zv901'}}), ''),
        'no_product': (Sim, dict(set={'props': {}}), ''),
        'verity': (Sim, dict(over=[(MOUNT, '/dev/block/dm-3 on /vendor type ext4 (ro,seclabel)\n')]), ''),
        'no_vendor': (Sim, dict(over=[(MOUNT, 'tmpfs on /dev type tmpfs (rw)\n')]), ''),
        'proc_mounts': (Sim, dict(over=[(MOUNT, '/dev/block/by-name/vendor /vendor ext4 ro,relatime 0 0\n')]), ''),
        'full': (Sim, dict(over=[(r'^df', 'x\n/dev/x 300000 299000 1030 99% /vendor\n')]), ''),
        'df_unreadable': (Sim, dict(over=[(r'^df', 'df: no\n')]), ''),
        'stays_writable': (Sim, dict(over=[(r'^mount -o remount,ro', '')]), ''),
        # Analog FPV, a start by charging
        'analog': (Sim, dict(over=[(TG, analog(t1=1, t1dir=1))]), ''),
        'analog_doubt': (Sim, dict(over=[(TG, analog(t1dir=1))]), ''),
        'analog_no_answer': (Sim, dict(over=[(TG, 'error: closed\n')]), ''),
        'charger_boot': (Sim, dict(over=[(TG, analog(bootmode=1))]), ''),
        'analog_process': (Sim, dict(over=[(TG, analog(raw='tgd=88 other\n'))]), ''),
        'analog_locks': (Sim, dict(over=[(TG, analog(slock_ino=77, raw='lock=1: FLOCK  ADVISORY  WRITE 900 fd:01:77 0 EOF\n'))]), ''),
        'analog_other_lock': (Sim, dict(over=[(TG, analog(slock_ino=77, raw='lock=1: FLOCK  ADVISORY  WRITE 900 fd:01:78 0 EOF\n'
                                                          'ui=5 tg=0 ours=0 start=9\n'))]), ''),
        'analog_screen': (Sim, dict(over=[(TG, analog(raw='ui=5 tg=1 ours=0 start=9\n'))]), ''),
        'analog_service': (Sim, dict(over=[(TG, analog(p_boot='running'))]), ''),
        'analog_cut': (Sim, dict(over=[(TG, analog(end=''))]), ''),
        'analog_locks_unread': (Sim, dict(over=[(TG, analog(locks_rc=1))]), ''),
        'foreign_screen': (Sim, dict(over=[(r'^echo svc=', 'svc=running\nforeign=12\n')]), ''),
        # copying
        'damaged_copy': (Sim, dict(set={'corrupt': {'hook_menu.so'}}), ''),
        'copied_already': (Sim, dict(set={'files': 'ALL'}), ''),
        'first_push_refused': (Sim, dict(over=[(r'^push /data', 'push x -> /data/local/tmp/natartos_watchdog.sh.tmp failed: '
                                                'adb: error: failed to copy: remote couldn\'t create file: Permission denied')]), ''),
        'first_push_refused_facts': (Sim, dict(over=[
            (r'^push /data', 'adb: error: stat failed when trying to push to /data/local/tmp/x.tmp: Permission denied'),
            (r'^cat /proc/self/attr/current', 'u:r:su:s0\0'), (r'^pidof adbd', '321\n'),
            (r'^ls -ldZ', 'drwxr-xr-x 1 root /\ndrwxrwx--x 2 shell u:object_r:shell_data_file:s0 /data/local/tmp\n'),
            (r'^cat /sys/fs/selinux/enforce 2>&1', '1\n'), (r'^getprop ro.build.fingerprint', 'DJI/e3t/1\n'),
            (r'^cat /proc/self/status', 'Name:\tcat\nCapEff:\t0\nNoNewPrivs:\t0\nSeccomp:\t0\n'),
            (r'file_contexts', 'cat: /x: No such file\n/data/a  u:x\n/data/local/tmp(/.*)?  u:y\n')]), 'one'),
        'first_push_fails': (Sim, dict(over=[(r'^push /data', 'push failed: no space')]), ''),
        'closed_push_refused': (Sim, dict(closed=True, over=[(r'^push /data', 'remote secure_mkdirs failed: Permission denied')]), ''),
        'later_push_fails': (Sim, dict(over=[(r'^push /vendor.*bridge', 'push failed: no space')]), ''),
        # the screen program and the bridge
        'earlier_receiver': (Sim, dict(ui=dict(loop=['50'], ours=['51'], stock=[], svc='stopped', bridge=[])), ''),
        'earlier_receiver_stubborn': (Sim, dict(ui=dict(loop=['50'], ours=['51'], stock=[], svc='stopped', stubborn=True)), ''),
        'earlier_bridge_stays': (Sim, dict(ui=dict(loop=['50'], ours=['51'], stock=[], svc='stopped', bridge=['60'])), ''),
        'earlier_screen_stays': (Sim, dict(over=[(r'^echo svc=', 'svc=running\nours=12\n')]), ''),
        'no_start': (Sim, dict(ui=dict(stock=[], svc='stopped', no_start=True)), ''),
        'blind_ok': (Sim, dict(over=[(r'^echo svc=', 'svc=running\n'), (r'^tail -n 200', 'x watching (pid 4)\nacting: stop\n'
                                     'the goggles run their own dji_glasses again\n')]), ''),
        'blind_bad': (Sim, dict(over=[(r'^echo svc=', 'svc=running\n'), (r'^tail -n 200', "acting: stop\nWARNING: the goggles' "
                                      'own dji_glasses did not come back\n')]), ''),
        'blind_unknown': (Sim, dict(over=[(r'^echo svc=', 'svc=running\n'), (r'^tail -n 200', 'acting: stop\nthe goggles run '
                                          'their own dji_glasses again\nwatching (pid 5)\n')]), ''),
        'blind_both': (Sim, dict(over=[(r'^echo svc=', 'svc=running\n'), (r'^tail -n 200', 'acting: stop\nSELinux: no restore '
                                       "file\nWARNING: the goggles' own dji_glasses did not come back\n")]), ''),
        'loader_never': (Sim, dict(over=[loader_never]), ''),
        'loader_late': (Sim, dict(over=[(LOADER, lambda s, n: '' if n < 16 else None), (r'^tail -n 20 ', INJECT + 'pid=\nbin=x\n')]), ''),
        'loader_too_late': (Sim, dict(over=[loader_never, (r'^tail -n 20 ', INJECT + '[init.svc.dji_glasses]: [stopped]\npid=\n'
                                                           '[init.svc.dji_glasses2]: [x]\nbin=/system/bin/dji_glasses\n')]), ''),
        'loader_gives_up': (Sim, dict(over=[loader_never, (r'^tail -n 20 ', lambda s, n: INJECT if n < 3 else INJECT +
                                                           '12:00:09 GIVE UP after 3\npid=7\nbin=\n')]), ''),
        'bridge_silent': (Sim, dict(over=[(r'^cat /proc/net/tcp', '0: 0100007F:A5B4 00000000:0000 06\n')]), ''),
        'bridge_stays': (Sim, dict(ui=dict(bridge=['60'])), ''),
        'forward_fails': (Sim, dict(over=[(r'^forward', 'adb forward failed: cannot bind')]), ''),
    }


def record(name, kind, fault=None, at=None, seen=False):
    make, options, copy = units()[name]
    if copy:
        options['dump'] = dump(copy)
    files = options.get('set', {}).get('files')
    if files == 'ALL':
        options['set']['files'] = {dg.REMOTE[n]: dg._sha256(DIST / n) for n in dg.PAYLOAD}
    unit = make(**options)
    tape = Tape(fault, at)
    adb = Recorder(unit, tape, copy)
    dg.time, dg.DIST, dg.SESSION, dg.ANALOG_SEEN = tape, DIST, fresh(), lambda: seen
    dg._STEP_DONE[:] = []
    tg_coexist.new_run()
    said, error = [], None

    def log(line=''):
        said.append('log ' + line)

    def warn(line=''):
        said.append('warn ' + line)
    shielded = []       # from the final stop on nothing can interrupt the Swift any more, so no Stop is recorded there
    stop_receiver = dg.stop_receiver

    def noted_stop(*a, **kw):
        shielded.append(len(tape.ops))
        return stop_receiver(*a, **kw)
    dg.stop_receiver = noted_stop
    try:
        if kind == 'install':
            dg.deploy(adb, log=log, warn=warn)
        else:
            dg.uninstall(adb, log=log)
    except KeyboardInterrupt:
        error = ['interrupted', '']
    except dg.SelinuxWriteMismatch as e:
        error = ['stoppedForSafety', str(e)]
    except dg.TmpRefused as e:
        error = ['firstFileRefused', e.summary]
    except dg.TgRefused as e:
        error = ['tinkerglass', str(e)]
    except (RuntimeError, SystemExit) as e:
        error = ['other', str(e)]
    finally:
        dg.stop_receiver = stop_receiver
    working = min([len(tape.ops), *shielded])
    # the end of the session, as mac-app/backend/gl_session.make_stop_once
    s = dg.SESSION
    if kind == 'install' and (s.get('receiver_started') or s.get('selinux_wrote') or s.get('unrestorable')):
        dg.stop_receiver(adb, log=log, warn=warn)
    end = dict(owes=bool(s.get('selinux_wrote')), blocked=bool(s.get('blocked')), started=bool(s.get('receiver_started')),
               cannot_restore=bool(s.get('unrestorable')))
    return dict(ops=tape.ops, working=working, said=said, error=error, end=end, kind=kind, seen=seen)


def recordings():
    out = {}
    for name in units():
        for kind in ('install', 'uninstall'):
            out['%s/%s' % (name, kind)] = record(name, kind)
    for name in ('analog_cut', 'analog_locks_unread', 'analog_process', 'analog_other_lock'):
        out[name + '/install/seen'] = record(name, 'install', seen=True)
    for name in ('plain', 'mode_771', 'closed', 'cached', 'earlier_receiver', 'unknown_firmware'):
        for kind in ('install', 'uninstall'):
            whole = out['%s/%s' % (name, kind)]
            for fault in ('stop', 'lost', 'silent'):
                last = whole['working'] if fault == 'stop' else len(whole['ops'])
                step = 1 if name in ('plain', 'closed') else 3
                for at in range(0, last, step):
                    out['%s/%s/%s at %d' % (name, kind, fault, at)] = record(name, kind, fault, at)
    return out


def packed(recorded):
    """The same with every distinct step and line kept once, and beginnings shared with an earlier recording."""
    steps, lines, out, previous = {}, {}, {}, []

    def number(table, item):
        return table.setdefault(json.dumps(item, ensure_ascii=False), len(table))
    for name, r in recorded.items():
        ops = [number(steps, op) for op in r.pop('ops')]
        base = out.get('/'.join(name.split('/')[:2]))
        whole = base and base['all'] or []
        same = next((i for i, (a, b) in enumerate(zip(ops, whole)) if a != b), min(len(ops), len(whole)))
        out[name] = dict(r, said=[number(lines, line) for line in r['said']], same=same, ops=ops[same:], all=ops)
    for r in out.values():
        del r['all'], r['working']
    return dict(steps=[json.loads(s) for s in steps], lines=[json.loads(s) for s in lines], recordings=out,
                dumps={k: v for k, v in DUMPS.items()})


def health_cases():
    tz = 'TZ /z {} cpu\n'
    df = 'Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/x 300 250 50 83% /vendor\n'
    texts = ['', tz.format(45000), tz.format(45) + tz.format(61000), tz.format(70000), tz.format(999999), tz.format('x'),
             tz.format(59999) + 'TRIP 55000\nTRIP 1000\nTRIP\n', tz.format(40500) + 'PS /p Battery 15\n' + df,
             tz.format(40500) + 'PS /p battery 7\n', tz.format(40500) + 'PS /p USB 3\nPS /p Battery 101\nPS /q Battery 80\n',
             tz.format(61000) + 'PS /p Battery 10\n', 'adb timed out after 2 s', tz.format(-5000) + df]
    cases = []
    for text in texts:
        for limit in ('', '50', 'x'):
            os.environ['SHRAMKO_HEALTH_STOP_C'] = limit
            cases.append(dict(text=text, limit=limit, result=dg.parse_health(text)))
    os.environ.pop('SHRAMKO_HEALTH_STOP_C')
    return cases


def adb_cases():
    rows = ['', 'List of devices attached', 'abc\tdevice product:e3t model:X transport_id:7', 'abc device',
            '(no serial number)  device transport_id:3', 'abc   no permissions (user in plugdev group); see [x] transport_id:4',
            'abc unauthorized usb:1-1 transport_id:12', 'abc newstate more words', 'abc', '  abc offline  ']
    return [dict(row=r, parsed=dg.parse_device_row(r), transport=dg.Adb._transport_of((dg.parse_device_row(r) or ('',) * 3)[2]))
            for r in rows]


def documents():
    for key in ENV_KEYS:
        os.environ.pop(key, None)
    saved = {k: getattr(dg, k) for k in ('time', 'DIST', 'SESSION', 'ANALOG_SEEN')}
    try:
        return {'deploy.json': packed(recordings()), 'health.json': health_cases(), 'adb.json': adb_cases()}
    finally:
        for key, value in saved.items():
            setattr(dg, key, value)


def text_of(document):
    if isinstance(document, list):
        return json.dumps(document, indent=1, ensure_ascii=False) + '\n'
    compact = dict(ensure_ascii=False, separators=(',', ':'))
    parts = []
    for key in ('steps', 'lines'):
        parts.append('"%s":[\n%s\n]' % (key, ',\n'.join(json.dumps(i, **compact) for i in document[key])))
    parts.append('"recordings":{\n%s\n}' % ',\n'.join('%s:%s' % (json.dumps(k), json.dumps(v, **compact))
                                                     for k, v in document['recordings'].items()))
    parts.append('"dumps":' + json.dumps(document['dumps'], **compact))
    return '{%s}\n' % ',\n'.join(parts)


def main():
    start = real_time.time()
    write_dist()
    for name, document in documents().items():
        (OUT / name).write_text(text_of(document), encoding='utf-8')
        print('wrote', (OUT / name).relative_to(REPO), (OUT / name).stat().st_size // 1024, 'KB')
    print('%.0f s' % (real_time.time() - start))


if __name__ == '__main__':
    main()
