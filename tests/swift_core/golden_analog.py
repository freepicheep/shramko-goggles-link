"""Writes golden recordings of the Python analog modules for the Swift GogglesAnalog tests to compare with.

    python3 tests/swift_core/golden_analog.py

No goggles, no network, no adb. Run it again after a change to gui/analog*.py or orchestrator/tg_coexist.py;
tests/test_swift_core_golden.py fails while the committed files are out of date.
Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import base64
import hashlib
import io
import json
import random
import sys
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO))
sys.path.insert(0, str(REPO / 'orchestrator'))

from gui import analog, analog_channel as ch, analog_runner as ar  # noqa: E402
import tg_coexist as tg  # noqa: E402

OUT = REPO / 'swift-core' / 'Tests' / 'GogglesAnalogTests' / 'Golden'
FIX = REPO / 'tests' / 'fixtures' / 'analog'


def channel_cases():
    write_paths = [
        '/vendor/tinkerglass', '/vendor/tinkerglass/', '/vendor/tinkerglass/current/bin/tgd',
        '/data/tinkerglass/', '/data/vendor/tinkerglass/', '/data/shramko-analog/',
        '/data/local/shramko-analog/', '/cache/upgrade_test/', '/mnt/media_rw/sdcard0/DCIM/',
        '/tmp/odji_rows.shm', '/tmp/odji_rows.shm/', '/tmp/other.shm',
        '/data/local/tmp/', '/data/local/tmp/shramko-v04/', '/data/local/tmp/analog_ok',
        '/data/local/tmp/natartos_watchdog.state', '/data/local/tmp/natartos_watchdog.state/',
        '/data/local/tmp/natartos_watchdog.state.tmp', '/data/local/tmp/natartos_watchdog.state.b64',
        '/data/local/tmp/eyepiece.lock', '/data/local/tmp/eyepiece.lock.tmp',
        '/data/local/tmp/natartos_tg_paused', '/data/local/tmp/eyepiece_bridge',
        '/data/local/tmp/usb_adb.sh.b64', '/data/local/tmp/.ggl_probe_1234',
        '/data/local/tmp/.ggl_probe_1234.m', '/data/local/tmp/sub/eyepiece.lock',
        '/system/bin/sh', '/System/x', '/dev/block/sda', '/vendor/tinkerglass/bootloader',
        '/vendor/tinkerglass/radio_fw', '/vendor/tinkerglass/reboot_me',
        '/vendor/tinkerglass/../system', '/vendor/tinkerglass/./a', 'relative/path',
        '/vendor/tinkerglass/a b', '', '/',
    ]
    tmp_entries = [
        {'version': 'v0.5.1-alpha', 'zip_sha256': '570d9d16e2cef25622d6fd1a2daa2a6a9259019d3d74838fecda057f327ce741',
         'writes': ['/data/local/tmp/']},
        {'version': 'v0.3.1-alpha', 'zip_sha256': '9198c795008b288470b5d296d4908bb473a560d2c83a6346d66b5bd1bd1200d9',
         'writes': ['/data/local/tmp']},
        {'version': 'v0.5.2-alpha', 'zip_sha256': 'c0092093bf6eb26219587752932ff5806052bc071e4eac95c85842bfae9012af',
         'writes': ['/data/local/tmp/']},
        {'version': 'v0.5.2-alpha', 'zip_sha256': 'c0092093bf6eb26219587752932ff5806052bc071e4eac95c85842bfae9012af',
         'writes': ['/data/local/tmp/natartos_watchdog.state', '/vendor/tinkerglass/']},
    ]
    wrote_cases = [
        (['/vendor/tinkerglass/'], None),
        (['/vendor/tinkerglass/'], ['/vendor/tinkerglass/a', '/vendor/tinkerglass/b/c']),
        (['/vendor/tinkerglass/'], ['/data/tinkerglass/x']),
        (['/vendor/tinkerglass/', '/data/local/tmp/'], ['/data/local/tmp/eyepiece.lock']),
        (['/tmp/odji_rows.shm'], ['/tmp/odji_rows.shm']),
        (['/tmp/odji_rows.shm'], ['/tmp/odji_rows.shm/sub']),
    ]
    adb_versions = [
        'Android Debug Bridge version 1.0.41\nVersion 37.0.3-16887417\nInstalled as /usr/bin/adb\n',
        'Version 35.0.2-12147458\r\n',
        'Version 1.0+custom\t\n',
        'no version line',
        'Version -bad\n',
        '',
    ]
    urls = [
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/download/v0.5.2-alpha/analog-v0.5.2-alpha.zip',
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/download/v0.5.2-alpha/notzip.tar',
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/download/v0.5.2-alpha/a/b.zip',
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/download/../x.zip',
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/tag/v0.5.2-alpha',
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/blob/main/README.md#section-1',
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/blob/main/README.md#bad/anchor',
        'https://example.com/releases/download/v1/a.zip',
        'https://github.com/AndriiShramko/shramko-analog-fpv-link/' + 'a' * 260,
    ]
    member_names = [
        'analog-v0.5.2/analog_cli.py', 'analog-v0.5.2/', '', 'a' * 241, '/abs/file', 'C:drive',
        'a\\b', 'a:b', 'a*b', 'a\x01b', 'a\x7fb', 'a//b', 'a/../b', './a', 'a./b', 'a /b',
        'dir/CON', 'dir/nul.txt', 'dir/COM1.py', 'dir/lpt9', 'dir/LPT\u00b9', 'dir/aux .txt',
        'dir/console.py', 'dir/a.b/c_d-e.py',
    ]
    model_entries = [
        {}, {'model': 'goggles3'}, {'model': 'DJI Goggles 3'}, {'model': 'G3'}, {'model': 'e3t_zv902'},
        {'model': 'zv-902'}, {'model': 'n3'}, {'model': 'g2'}, {'model': 'integra'},
        {'model': None}, {'model': 3}, {'model': ['g3']}, {'model': 'unknown'},
    ]
    base_v = {
        'version': 'v0.5.2-alpha',
        'zip_sha256': 'c0092093bf6eb26219587752932ff5806052bc071e4eac95c85842bfae9012af',
        'entry': {'kind': 'python', 'path': 'pkg/analog_cli.py', 'protocol': 'menu-cli/1'},
        'adb_version': '37.0.3-16887417',
        'writes': ['/vendor/tinkerglass/', '/data/local/tmp/natartos_watchdog.state'],
        'needs_channel': False,
    }
    start_cases = [
        (base_v, '37.0.3-16887417'),
        (base_v, None),
        (base_v, '35.0.0'),
        (dict(base_v, entry={'kind': 'powershell', 'path': 'pkg/launcher.ps1', 'protocol': 'oneclick/1'}), '37.0.3-16887417'),
        (dict(base_v, entry={'kind': 'python', 'path': 'pkg/other.py', 'protocol': 'menu-cli/1'}), '37.0.3-16887417'),
        (dict(base_v, entry={'kind': 'python', 'path': '../analog_cli.py', 'protocol': 'menu-cli/1'}), '37.0.3-16887417'),
        (dict(base_v, writes=[]), '37.0.3-16887417'),
        (dict(base_v, writes=['/data/local/tmp/']), '37.0.3-16887417'),
        (dict(base_v, needs_channel=True), '37.0.3-16887417'),
    ]

    # Signed channels from repo & fixtures
    channels = []
    for label, jpath, spath in [
        ('builtin', ch.BUILTIN_COPY, ch.BUILTIN_COPY.with_suffix('.json.sig')),
        ('serial1', FIX / 'channel_serial1.json', FIX / 'channel_serial1.json.sig'),
        ('serial2', FIX / 'channel_serial2.json', FIX / 'channel_serial2.json.sig'),
    ]:
        data = jpath.read_bytes()
        sig = spath.read_bytes()
        signer = ch.signer_of(data, sig)
        doc = ch.check_bytes(data, sig)
        view = ch.ChannelView('online', doc, None, validated_at=1765650000.0, now=1765650100.0,
                              ggl_version='1.7.1', adb_version='37.0.3-16887417')
        old_view = ch.ChannelView('cache', doc, 'offline', validated_at=1765650000.0,
                                  now=1765650000.0 + ch.INSTALL_FRESH_S + 10,
                                  ggl_version='1.7.1', adb_version='37.0.3-16887417')
        offers = {}
        for inc in ('38460', '32055', '99999'):
            g = view.for_goggles('e3t_zv902', inc)
            g_old = old_view.for_goggles('e3t_zv902', inc)
            maint = view.maintenance_entry('e3t_zv902', inc)
            offers[inc] = {
                'known': g['known'],
                'fw_name': g.get('fw_name'),
                'fw_list': g.get('fw_list'),
                'main_version': g['main']['version'] if g.get('main') else None,
                'main_cards': g['main']['cards'] if g.get('main') else None,
                'main_runnable': g['main']['runnable'] if g.get('main') else None,
                'main_why_not': g['main']['why_not'] if g.get('main') else None,
                'main_cards_stale': g_old['main']['cards'] if g_old.get('main') else None,
                'others': [{'version': o['version'], 'cards': o['cards'], 'runnable': o['runnable'],
                            'why_not': o['why_not']} for o in g.get('others', [])],
                'maintenance': maint['version'] if maint else None,
            }
        channels.append({
            'label': label, 'rel': jpath.relative_to(REPO).as_posix(),
            'signer': signer, 'serial': doc['serial'], 'published': doc['published'],
            'withdrawn': doc['withdrawn'], 'known_names': view.known_firmware_names(),
            'date': view.date, 'offers': offers,
        })

    # Real zlib-deflated ZIP archive (exercises fixed Huffman BTYPE=01 and dynamic Huffman BTYPE=10)
    zbuf = io.BytesIO()
    rng = random.Random(2026)
    small_py = b'#!/usr/bin/env python3\nprint("analog_cli fixed huffman ok")\n'
    large_blob = (b'SHRAMKO-ANALOG-FPV-FRAME-HEADER-0123456789\n' * 300
                  + bytes(rng.getrandbits(8) for _ in range(4096))
                  + b'END-OF-DYNAMIC-HUFFMAN-STREAM\n' * 120)
    with zipfile.ZipFile(zbuf, 'w', compression=zipfile.ZIP_DEFLATED) as zf:
        for name, content in [('pkg/analog_cli.py', small_py), ('pkg/payload.bin', large_blob)]:
            zi = zipfile.ZipInfo(name, date_time=(2026, 12, 19, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zf.writestr(zi, content)
    zip_bytes = zbuf.getvalue()

    return {
        'write_allowed': [[p, ch.write_allowed(p)] for p in write_paths],
        'tmp_folder_ok': [[e, ch.tmp_folder_ok(e)] for e in tmp_entries],
        'wrote_as_declared': [[w, r, ch.wrote_as_declared(w, r)] for w, r in wrote_cases],
        'parse_adb_version': [[t, ch.parse_adb_version(t)] for t in adb_versions],
        'urls': [[u, ch.zip_url_ok(u), ch.notes_url_ok(u)] for u in urls],
        'member_problem': [[m, ch.member_problem(m) is not None] for m in member_names],
        'model_is_goggles3': [[e, ch.model_is_goggles3(e)] for e in model_entries],
        'start_problems': [[v, a, ch.start_problems(v, a)] for v, a in start_cases],
        'channels': channels,
        'deflated_zip': {
            'b64': base64.b64encode(zip_bytes).decode('ascii'),
            'size': len(zip_bytes),
            'sha256': hashlib.sha256(zip_bytes).hexdigest(),
            'entry_sha256': hashlib.sha256(small_py).hexdigest(),
            'payload_sha256': hashlib.sha256(large_blob).hexdigest(),
            'payload_len': len(large_blob),
        },
    }


def _tg_lines(**kw):
    d = {
        't1': '1', 't1dir': '1', 'state_rc': '0', 'armed': '1', 'disabled': '0',
        't4.attempts': '0', 't4.last_boot': '100', 't4.last_crash': '',
        'session': 'tgd=101 ui=202 mode=boot healthy=1',
        'tgd': ['101 boot'],
        'ui': ['202 tg=1 ours=0 start=5000'],
        'uptime': '300.0', 'boot_id': 'boot-aaa-111',
        'locks_rc': '0', 'lock': ['1: FLOCK ADVISORY WRITE 101 00:1a:777 0 EOF'],
        'slock_ino': '777', 'vendor_ino': '888', 'svlock_ino': '999',
        'analog_view': '', 't5a': [], 't5b': '', 't5b_age': '',
        't5d': [], 't5d_rc': 'absent',
        'sel': 'Permissive', 'enf': '0',
        'p_boot': 'running', 'p_tg': 'stopped', 'p_ui': 'stopped', 'p_sdrs': 'running',
        'marker': '', 'wd': [], 'wd_check': 'done', 'wd_sha': '',
        'bootmode': '0', 'tg_check': 'done',
    }
    d.update(kw)
    out = []
    for k, v in d.items():
        if isinstance(v, list):
            for item in v:
                if k in ('t5a', 't5d'):
                    out.append(f'{k}.{item}')
                else:
                    out.append(f'{k}={item}')
        else:
            out.append(f'{k}={v}')
    return '\n'.join(out) + '\n'


def coexist_cases():
    wd_sha = 'a' * 64
    scenarios = [
        ('no_tg', _tg_lines(t1='0', t1dir='0', session='', tgd=[], ui=['202 tg=0 ours=0 start=5000'],
                            lock=[], sel='Enforcing', enf='1', p_boot='', p_ui='running'), None),
        ('dir_only_doubt', _tg_lines(t1='0', t1dir='1'), None),
        ('incomplete', _tg_lines(tg_check=''), None),
        ('other_wd_b8', _tg_lines(wd=['555'], wd_sha='b' * 64), None),
        ('same_wd_ok', _tg_lines(wd=['555'], wd_sha=wd_sha), False),
        ('early_boot', _tg_lines(uptime='90.5'), False),
        ('boot_starting_no_session', _tg_lines(p_boot='running', session='', tgd=[], lock=[]), None),
        ('sel_disagree', _tg_lines(sel='Enforcing', enf='0'), False),
        ('locks_unread', _tg_lines(locks_rc='1'), False),
        ('analog_conf_unread', _tg_lines(t5d_rc='unread'), False),
        ('paused_marker_clean', _tg_lines(marker='boot-aaa-111 tgd=101', session='', tgd=[], lock=[],
                                          ui=['303 tg=0 ours=0 start=10000'], p_boot='stopped', p_ui='running'), None),
        ('paused_marker_enforcing', _tg_lines(marker='boot-aaa-111 tgd=101', session='', tgd=[], lock=[],
                                              sel='Enforcing', enf='1', p_boot='stopped', p_ui='running'), None),
        ('paused_marker_boot_live_b4', _tg_lines(marker='boot-aaa-111 tgd=101'), False),
        ('paused_marker_start_ram_b7', _tg_lines(marker='boot-aaa-111 tgd=101',
                                                 session='tgd=101 ui=202 mode=start healthy=1', tgd=['101 start']), True),
        ('paused_marker_start_noram_b7b', _tg_lines(marker='boot-aaa-111 tgd=101',
                                                    session='tgd=101 ui=202 mode=start healthy=1', tgd=['101 start']), False),
        ('live_ram_true_b7', _tg_lines(), True),
        ('live_ram_none_b3', _tg_lines(), None),
        ('live_start_mode_b7b', _tg_lines(session='tgd=101 ui=202 mode=start healthy=1', tgd=['101 start']), False),
        ('live_enforcing_b3', _tg_lines(sel='Enforcing', enf='1'), False),
        ('live_unarmed_b3', _tg_lines(armed='0'), False),
        ('live_disabled_b3', _tg_lines(disabled='1'), False),
        ('live_analog_viewing_b1', _tg_lines(analog_view='404', t5b='state=viewing', t5b_age='2'), False),
        ('live_analog_stale_b1_on', _tg_lines(analog_view='404', t5b='state=viewing', t5b_age='12'), False),
        ('live_analog_svlock_b1_on', _tg_lines(lock=['1: FLOCK ADVISORY WRITE 101 00:1a:777 0 EOF',
                                                     '2: FLOCK ADVISORY WRITE 404 00:1a:999 0 EOF']), False),
        ('live_analog_due_b2', _tg_lines(uptime='55.0', ui=['202 tg=1 ours=0 start=5000'],
                                         t5d=['mode=1', 'locked=1', 'freq=5800'], t5d_rc='0'), False),
        ('live_analog_due_after_early_b2', _tg_lines(uptime='205.0', ui=['202 tg=1 ours=0 start=20000'],
                                                     t5d=['mode=1', 'locked=1', 'freq=5800'], t5d_rc='0'), False),
        ('live_analog_chosen_b1_o4', _tg_lines(t5d=['mode=1', 'locked=0', 'freq=0'], t5d_rc='0'), False),
        ('live_unhealthy_b2', _tg_lines(session='tgd=101 ui=202 mode=boot healthy=0'), False),
        ('live_clean_handover_c', _tg_lines(), False),
        ('no_live_enforcing_today_e', _tg_lines(session='', tgd=[], lock=[], sel='Enforcing', enf='1',
                                                p_boot='stopped', p_ui='running', ui=['202 tg=0 ours=0 start=5000']), None),
        ('no_live_permissive_b3', _tg_lines(session='', tgd=[], lock=[], sel='Permissive', enf='0',
                                            p_boot='stopped', p_ui='running', ui=['202 tg=0 ours=0 start=5000']), None),
        ('no_live_ui_stopped_b3', _tg_lines(session='', tgd=[], lock=[], sel='Enforcing', enf='1',
                                            p_boot='stopped', p_ui='stopped', ui=[]), None),
        ('no_live_ui_ours_today_e', _tg_lines(session='', tgd=[], lock=[], sel='Enforcing', enf='1',
                                              p_boot='stopped', p_ui='stopped', ui=['202 tg=0 ours=1 start=5000']), None),
        ('no_live_ptg_running_b3', _tg_lines(session='', tgd=[], lock=[], sel='Enforcing', enf='1',
                                             p_boot='stopped', p_tg='running', p_ui='running'), None),
    ]
    parsed = []
    for name, text, ram_val in scenarios:
        st = tg.parse_tg_state(text)
        decision = tg.decide(st, wd_sha, ram=lambda v=ram_val: v)
        parsed.append({
            'name': name, 'text': text, 'ram': ram_val,
            'installed': st['installed'], 'complete': st['complete'], 'doubt': st['doubt'],
            'sel': st['sel'], 'bootmode': st['bootmode'], 'live': st['live'],
            'session_ok': st['session_ok'], 'stale': st['stale'], 't5c': st['t5c'],
            'analog_state': tg.analog_state(st), 'decision': decision,
            'ui_doubt_no_ours': tg.tg_ui_doubt(st, ours_seen=False),
            'ui_doubt_ours': tg.tg_ui_doubt(st, ours_seen=True),
        })
    ram_texts = [
        '{"ok": true, "ram": false}\n',
        '{"ok": true, "ram": true}\n',
        '{"ok": false, "ram": false}\n',
        '{"ok": true, "ram": "false"}\n',
        '{"ok": true}\n',
        'noise\n{"ok": true, "ram": true}\n',
        'ram=true\n', 'ram: false\n', 'ram=1\n', 'ram=0\n', 'ram=yes\n', 'ram=no\n',
        'something else\n', '',
    ]
    stop_cmds = []
    for name, st_in in [
        ('valid', {'session': {'tgd': '101', 'ui': '202'}, 'boot_id': 'abc-123'}),
        ('bad_pid', {'session': {'tgd': '101;rm', 'ui': '202'}, 'boot_id': 'abc-123'}),
        ('bad_boot', {'session': {'tgd': '101', 'ui': '202'}, 'boot_id': 'abc 123'}),
        ('missing', {'session': {}, 'boot_id': ''}),
    ]:
        stop_cmds.append({'name': name, 'session': st_in['session'], 'boot_id': st_in['boot_id'],
                          'cmd': tg.tg_stop_cmd(st_in)})
    refusals = []
    for code in ('B0', 'B1', 'B3', 'B4', 'B10', 'P1_no', 'UNKNOWN'):
        for paused, changed in ((False, False), (True, False), (False, True)):
            e = tg.refusal(code, paused=paused, changed=changed)
            refusals.append({'code': code, 'paused': paused, 'changed': changed, 'text': e.text})
    end_cases = []
    for paused in (False, True):
        for inst in (False, True):
            for sel_w in (False, True):
                for radio in (False, True):
                    s = {'tg_paused': paused, 'tg_installed': inst, 'selinux_wrote': sel_w, 'radio_not_back': radio}
                    end_cases.append({'session': s, 'lines': tg.end_lines(s)})
    return {
        'wd_sha': wd_sha,
        'tg_state_cmd': tg.TG_STATE,
        'vendor_rw_cmd': tg.VENDOR_RW,
        'tgd_status_cmd': tg.TGD_STATUS,
        'ui_after_cmd': tg.UI_AFTER,
        'scenarios': parsed,
        'status_ram': [[t, tg.status_ram(t)] for t in ram_texts],
        'stop_cmds': stop_cmds,
        'refusals': refusals,
        'end_lines': end_cases,
    }


def runner_cases():
    serials = ['987654321ABCDEF', 'emulator-5554', '127.0.0.1:5555', '-bad', '', 'a b', 'x' * 65]
    finals = [
        '{"contract": 1, "protocol": "menu-cli/1", "verb": "status", "ok": true, "state": "not_installed"}',
        '{"a": 1, "a": 2}',
        '{"a": NaN}',
        '{"a": Infinity}',
        '[1, 2, 3]',
        'not json',
        '',
    ]
    def fin(verb, ok=True, state='not_installed', **extra):
        return {'contract': 1, 'protocol': 'menu-cli/1', 'verb': verb, 'ok': ok, 'state': state, **extra}

    judge_cases = [
        ('status', 0, fin('status', True, 'on_at_power_on'), None, ''),
        ('try', 0, fin('try', True, 'temporary_until_power_off'), ['/vendor/tinkerglass/'], ''),
        ('try', 2, fin('try', False, 'not_installed', code='risk'), None, ''),
        ('try', 3, fin('try', False, 'not_installed', code='busy'), None, ''),
        ('try', 64, None, None, ''),
        ('try', 1, fin('try', False, 'not_installed', code='boom'), None, ''),
        ('install', 0, fin('install', True, 'on_at_power_on', result={'wrote': ['/vendor/tinkerglass/a']}),
         ['/vendor/tinkerglass/'], ''),
        ('install', 0, fin('install', True, 'on_at_power_on', result={'wrote': ['/system/bin/x']}),
         ['/vendor/tinkerglass/'], ''),
        ('end', 0, fin('end', True, 'not_installed', stock_now=True, needs_power_cycle=False), None, ''),
        ('end', 0, fin('end', True, 'not_installed', stock_now=False, needs_power_cycle=True), None, ''),
        ('end', 0, fin('end', True, 'not_installed', stock_now=False, needs_power_cycle=False), None, ''),
        ('end', 0, fin('end', True, 'not_installed'), None, 'line\nNOT FULLY RESTORED\n'),
        ('end', 64, None, None, ''),
        ('remove', 0, fin('remove', True, 'not_installed', stock_now=True, needs_power_cycle=False), None, ''),
        ('remove', 0, fin('remove', True, 'on_at_power_on'), None, ''),
        ('boot-off', 0, fin('boot-off', True, 'installed_not_at_power_on', stock_now=False, needs_power_cycle=False), None, ''),
        ('boot-off', 0, fin('boot-off', True, 'turned_off'), None, ''),
        ('boot-off', 0, fin('boot-off', True, 'on_at_power_on'), None, ''),
        ('usb-off', 0, fin('usb-off', True, 'on_at_power_on'), None, ''),
        ('usb-on', 0, fin('usb-on', True, 'paused_after_failed_starts'), None, ''),
    ]
    agrees_cases = [
        ('end', 0, fin('status', True, 'not_installed'), ''),
        ('end', 0, fin('status', True, 'temporary_until_power_off'), ''),
        ('remove', 0, fin('status', True, 'not_installed'), ''),
        ('remove', 0, fin('status', True, 'not_installed'), 'NOT FULLY RESTORED'),
        ('boot-off', 0, fin('status', True, 'turned_off'), ''),
        ('boot-off', 0, fin('status', True, 'installed_not_at_power_on'), ''),
        ('boot-off', 0, fin('status', True, 'on_at_power_on'), ''),
        ('end', 1, fin('status', True, 'not_installed'), ''),
        ('end', 0, fin('end', True, 'not_installed'), ''),
    ]
    return {
        'serial_ok': [[s, ar.serial_ok(s)] for s in serials],
        'parse_final': [[s, ar.parse_final(s) is not None] for s in finals],
        'judge': [
            {'verb': v, 'rc': rc, 'final': f, 'writes': w, 'log': lg,
             'result': list(ar.judge(v, rc, f, writes=w, log_text=lg))}
            for v, rc, f, w, lg in judge_cases
        ],
        'status_agrees': [
            {'verb': v, 'rc': rc, 'final': f, 'log': lg, 'agrees': ar.status_agrees(v, rc, f, lg)}
            for v, rc, f, lg in agrees_cases
        ],
    }


def panel_cases():
    buses = ['Goggles3-ABC123', 'goggles3-abc123', 'e3t-5ED1A7C0', ' Goggles3-99 ', 'Integra-123', '', None]
    k1 = analog.bus_key('Goggles3-AAA111')
    k2 = analog.bus_key('Goggles3-BBB222')
    keep_cases = [
        ({}, 'Goggles3-AAA111', False),
        ({'keep': True}, 'Goggles3-AAA111', False),
        ({'keep': True}, 'Goggles3-AAA111', True),
        ({'keep_goggles': [k1]}, 'Goggles3-AAA111', False),
        ({'keep_goggles': [k1]}, 'Goggles3-AAA111', True),
        ({'keep_goggles': [k1]}, 'Goggles3-BBB222', False),
        ({'keep_goggles': [k1]}, None, False),
        ({'keep_goggles': [k1]}, None, True),
        ({'keep_goggles': 'corrupt'}, 'Goggles3-AAA111', True),
        ({'try_up': True}, 'Goggles3-AAA111', True),
        ({'power_cycle_goggles': [k1]}, 'Goggles3-AAA111', True),
        ({'power_cycle_goggles': [k1]}, 'Goggles3-BBB222', False),
        ({'power_cycle_goggles': [k1]}, None, False),
        ({'power_cycle_unknown': True}, 'Goggles3-BBB222', True),
        ({'power_cycle_goggles': 'corrupt'}, 'Goggles3-BBB222', False),
        ({'keep_goggles': [k1], 'try_up': True}, 'Goggles3-AAA111', False),
        ({'keep_goggles': [k2], 'power_cycle_goggles': [k1]}, 'Goggles3-AAA111', False),
    ]

    a2 = json.loads((FIX / 'a2_rows.json').read_text(encoding='utf-8'))['cases']
    extra_rows = [
        {'name': 'code asks check on ready', 'facts': {
            'usb': 'goggles3', 'channel_present': True, 'install_allowed': True,
            'codes': ['changed'],
            'read': {'ok': True, 'known': True, 'main_fw': True, 'fw_name': '01.00.1600',
                     'state': 'not_installed', 'main': {'version': 'v0.5.2-alpha', 'cards': ['temporary', 'permanent']}}}},
        {'name': 'code does not ask check', 'facts': {
            'usb': 'goggles3', 'channel_present': True, 'install_allowed': True,
            'codes': ['consent'],
            'read': {'ok': True, 'known': True, 'main_fw': True, 'fw_name': '01.00.1600',
                     'state': 'not_installed', 'main': {'version': 'v0.5.2-alpha', 'cards': ['temporary', 'permanent']}}}},
        {'name': 'older_ours', 'facts': {
            'usb': 'goggles3', 'channel_present': True,
            'read': {'ok': True, 'known': True, 'main_fw': True, 'state': 'not_installed',
                     'ours_pkg': False, 'ours_reason': 'older_ours'}}},
        {'name': 'running_outside', 'facts': {
            'usb': 'goggles3', 'channel_present': True,
            'read': {'ok': True, 'known': True, 'main_fw': True, 'state': 'temporary_until_power_off', 'ours': False}}},
        {'name': 'not_restored_other', 'facts': {
            'usb': 'goggles3', 'channel_present': True, 'not_restored_other': True}},
        {'name': 'goggles3_asks', 'facts': {
            'usb': 'goggles3', 'channel_present': True, 'asks': True}},
        {'name': 'held_on_ready', 'facts': {
            'usb': 'goggles3', 'channel_present': True, 'install_allowed': True, 'held': True,
            'read': {'ok': True, 'known': True, 'main_fw': True, 'fw_name': '01.00.1600',
                     'state': 'not_installed', 'main': {'version': 'v0.5.2-alpha', 'cards': ['temporary', 'permanent']}}}},
        {'name': 'guard_not_installed', 'facts': {
            'usb': 'goggles3', 'guard': True, 'channel_present': True,
            'read': {'ok': True, 'known': True, 'main_fw': True, 'state': 'not_installed'}}},
        {'name': 'guard_fw_changed', 'facts': {
            'usb': 'goggles3', 'guard': True, 'channel_present': True,
            'read': {'ok': True, 'known': True, 'main_fw': True, 'state': 'firmware_changed'}}},
        {'name': 'model_unread_adb', 'facts': {
            'usb': 'model_unread', 'adb': True, 'key': 'USB\\VID_2CA3&PID_0020\\1', 'channel_present': True}},
        {'name': 'model_unread_n3_fw', 'facts': {
            'usb': 'model_unread', 'adb': True, 'key': 'K1', 'channel_present': True,
            'read': {'ok': False, 'why': 'not_goggles3', 'detail': 'zv300', 'firmware': '01.00.0900', 'usb_key': 'K1'}}},
        {'name': 'model_unread_n3_other_fw', 'facts': {
            'usb': 'model_unread', 'adb': True, 'key': 'K1', 'channel_present': True,
            'read': {'ok': False, 'why': 'not_goggles3', 'detail': 'zv300', 'firmware': '01.00.0800', 'usb_key': 'K1'}}},
        {'name': 'model_unread_stale_key', 'facts': {
            'usb': 'model_unread', 'adb': False, 'key': 'K2', 'channel_present': True,
            'read': {'ok': False, 'why': 'not_goggles3', 'detail': 'zv300', 'firmware': '01.00.0900', 'usb_key': 'K1'}}},
        {'name': 'not_goggles3_on_g3_asks', 'facts': {
            'usb': 'goggles3', 'channel_present': True,
            'read': {'ok': False, 'why': 'not_goggles3', 'detail': 'zv901', 'firmware': None}}},
    ]
    rows = [{'name': c['name'], 'facts': c['facts'], 'out': analog.choose_row(c['facts'])} for c in a2 + extra_rows]

    codes = ['changed', 'consent', 'busy', 'usb_chosen_gone', 'not_read:no_adb', 'not_ours', 'dji_assistant', '']
    restore_reads = [
        {'ok': True, 'state': 'temporary_until_power_off', 'ours': True},
        {'ok': True, 'state': 'temporary_until_power_off', 'ours': False},
        {'ok': True, 'state': 'leftovers', 'ours': True},
        {'ok': True, 'state': 'leftovers', 'ours': False},
        {'ok': True, 'state': 'on_at_power_on', 'ours': True},
        {'ok': True, 'state': 'installed_not_at_power_on', 'ours': True},
        {'ok': True, 'state': 'firmware_changed', 'ours': True},
        {'ok': True, 'state': 'not_installed', 'ours': True},
    ]
    restore_matrix = []
    for r in restore_reads:
        for v in ('end', 'remove', 'boot-off', 'install'):
            restore_matrix.append({
                'read': r, 'verb': v,
                'restore_needed': analog.restore_needed(v, r),
                'restore_needed_unknown': analog.restore_needed_unknown(v, r),
                'meaningful_false': analog.meaningful_now(v, r, False),
                'meaningful_true': analog.meaningful_now(v, r, True),
            })

    census_cases = [
        ('empty', [], None),
        ('one_g3', [{'key': 'K1', 'bus_name': 'Goggles3-AAA', 'code': 'zv902', 'verdict': 'zv902',
                     'tinkerglass': False, 'g3': True, 'adb': False, 'asks': False}], None),
        ('one_g3_tg', [{'key': 'K1', 'bus_name': 'Goggles3-AAA', 'code': 'zv902', 'verdict': 'zv902',
                        'tinkerglass': True, 'g3': True, 'adb': True, 'asks': False}], None),
        ('two_g3', [
            {'key': 'K1', 'bus_name': 'Goggles3-AAA', 'code': 'zv902', 'verdict': 'zv902',
             'tinkerglass': False, 'g3': True, 'adb': False, 'asks': False},
            {'key': 'K2', 'bus_name': 'Goggles3-BBB', 'code': 'zv902', 'verdict': 'zv902',
             'tinkerglass': False, 'g3': True, 'adb': False, 'asks': False}], 'Goggles3-AAA'),
        ('g3_and_other_adb', [
            {'key': 'K1', 'bus_name': 'Goggles3-AAA', 'code': 'zv902', 'verdict': 'zv902',
             'tinkerglass': False, 'g3': True, 'adb': False, 'asks': False},
            {'key': 'K2', 'bus_name': 'Integra-BBB', 'code': 'zv901', 'verdict': 'not_zv902',
             'tinkerglass': False, 'g3': False, 'adb': True, 'asks': False}], None),
        ('g3_and_other_stock', [
            {'key': 'K1', 'bus_name': 'Goggles3-AAA', 'code': 'zv902', 'verdict': 'zv902',
             'tinkerglass': False, 'g3': True, 'adb': False, 'asks': False},
            {'key': 'K2', 'bus_name': 'Integra-BBB', 'code': 'zv901', 'verdict': 'not_zv902',
             'tinkerglass': False, 'g3': False, 'adb': False, 'asks': False}], None),
        ('e3t_asks', [{'key': 'K1', 'bus_name': 'e3t-5ED1A7C0', 'code': None, 'verdict': 'not_zv902',
                       'tinkerglass': False, 'g3': False, 'adb': False, 'asks': True}], None),
        ('chosen_gone', [{'key': 'K1', 'bus_name': 'Goggles3-AAA', 'code': 'zv902', 'verdict': 'zv902',
                          'tinkerglass': False, 'g3': True, 'adb': False, 'asks': False}], 'Goggles3-MISSING'),
        ('chosen_not_g3', [{'key': 'K1', 'bus_name': 'Integra-AAA', 'code': 'zv901', 'verdict': 'not_zv902',
                            'tinkerglass': False, 'g3': False, 'adb': False, 'asks': False}], 'Integra-AAA'),
        ('only_n3_adb', [{'key': 'K1', 'bus_name': 'GogglesN3-AAA', 'code': 'zv300', 'verdict': 'not_zv902',
                          'tinkerglass': False, 'g3': False, 'adb': True, 'asks': False}], None),
        ('two_non_g3', [
            {'key': 'K1', 'bus_name': 'Integra-AAA', 'code': 'zv901', 'verdict': 'not_zv902',
             'tinkerglass': False, 'g3': False, 'adb': False, 'asks': False},
            {'key': 'K2', 'bus_name': 'Other-BBB', 'code': None, 'verdict': 'unknown',
             'tinkerglass': False, 'g3': False, 'adb': False, 'asks': False}], None),
        ('other_dji', [{'key': 'K1', 'bus_name': 'Mini4Pro', 'code': None, 'verdict': 'unknown',
                        'tinkerglass': False, 'g3': False, 'adb': False, 'asks': False}], None),
    ]

    fw_listings = [
        '[ro.dji.version]: [01.00.0900]\n[ro.build.id]: [123]\n',
        '[ro.build.version.incremental]: [38460]\n[ro.dji.firmware.version]: [01.00.1600]\n',
        '[ro.product.device]: [e3t_zv300]\n',
        '',
    ]

    return {
        'bus_keys': [[b, analog.bus_key(b)] for b in buses],
        'keep_gate': [[s, b, p, analog.keep_gate(s, b, p)] for s, b, p in keep_cases],
        'rows': rows,
        'asks_check': [[c, analog.asks_check(c)] for c in codes],
        'restore_matrix': restore_matrix,
        'usb_facts': [{'name': n, 'census': c, 'chosen': ch_, 'out': analog.usb_facts(c, ch_)}
                      for n, c, ch_ in census_cases],
        'firmware_in': [[t, analog.firmware_in(t)] for t in fw_listings],
        'model_status': [
            ['n3', '01.00.0900', analog.model_status('n3', '01.00.0900')],
            ['n3', '01.00.0800', analog.model_status('n3', '01.00.0800')],
            ['n3', None, analog.model_status('n3', None)],
            ['g2', None, analog.model_status('g2', None)],
            ['integra', None, analog.model_status('integra', None)],
            ['g3', '01.00.1600', analog.model_status('g3', '01.00.1600')],
            ['unknown', None, analog.model_status('unknown', None)],
        ],
    }


def documents():
    return {
        'channel.json': channel_cases(),
        'coexist.json': coexist_cases(),
        'runner.json': runner_cases(),
        'panel.json': panel_cases(),
    }


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, document in documents().items():
        (OUT / name).write_text(json.dumps(document, ensure_ascii=False, sort_keys=True) + '\n', encoding='utf-8')
        print('wrote', (OUT / name).relative_to(REPO))


if __name__ == '__main__':
    main()
