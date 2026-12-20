#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Safety boundary and asset integrity audit for the Swift codebase.

Enforces that USB, adb, sockets, process spawning, and service-mode activation stay confined
to the audited files in core/, mac-app/, and windows-app/, and verifies the on-goggles
receiver checksums and shipped signed assets. Pure stdlib; never touches USB or adb.
"""
from __future__ import annotations

import hashlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def files_matching(folder: str, pattern: str) -> set[str]:
    base = ROOT / folder
    return {
        p.name
        for p in base.rglob('*')
        if p.suffix in ('.swift', '.c') and re.search(pattern, p.read_text(encoding='utf-8'))
    }


def check_boundaries() -> None:
    core = 'core/Sources'
    engine = 'mac-app/app/Sources/GogglesEngine'
    windows = 'windows-app/Sources'

    checks = [
        ('Mac USB confined to MacUSB.swift',
         files_matching(core, r'import IO(Kit|USBHost)|IOUSB|DeviceRequest'), {'MacUSB.swift'}),
        ('Windows WinUSB confined to CWindowsUSB.c & WindowsUSB.swift',
         files_matching(core, r'WinUsb_|sgl_link_(open|write)\('), {'CWindowsUSB.c', 'WindowsUSB.swift'}),
        ('Windows libusb0 confined to LibUSB0.* & WindowsUSB.swift',
         files_matching(core, r'sgl_libusb0_(load|nodes)\('), {'LibUSB0.c', 'LibUSB0.swift', 'WindowsUSB.swift'}),
        ('Linux libusb-1.0 confined to CLinuxUSB.c & LinuxUSB.swift',
         files_matching(core, r'sgl_linux_usb_(list|open|write|read|close)\('), {'CLinuxUSB.c', 'LinuxUSB.swift'}),
        ('Windows driver install confined to WindowsSetup.c',
         files_matching(core, r'DiInstallDevice|DiUninstallDevice|ShellExecute'), {'WindowsSetup.c'}),
        ('Windows driver elevation confined to WindowsSetup.c & WindowsDriver.swift',
         files_matching(core, r'sgl_(install_winusb|remove_node|run_as_administrator)\('),
         {'WindowsSetup.c', 'WindowsDriver.swift'}),
        ('DJI Assistant 2 is never force-killed in core',
         files_matching(core, r'TerminateProcess|WM_CLOSE|taskkill'), set()),
        ('Process spawning in core confined to Adb.swift, ChildProcess.swift & ReceiveRecorder.swift',
         files_matching(core, r'\bProcess\(\)|posix_spawn|NSTask'), {'Adb.swift', 'ChildProcess.swift', 'ReceiveRecorder.swift'}),
        ('Raw sockets confined to Connection.swift, PhoneListener.swift & ReceiveSource.swift',
         files_matching(core, r'\bsocket\('), {'Connection.swift', 'PhoneListener.swift', 'ReceiveSource.swift'}),
        ('Connection() confined to ReceiverLink.swift',
         files_matching(core, r'\bConnection\('), {'ReceiverLink.swift'}),
        ('Service mode activation confined to GogglesConnection.swift',
         files_matching(core, r'\.serviceModeRequest\('), {'GogglesConnection.swift'}),
        ('Mac GogglesEngine stays above USB/socket/process layers',
         files_matching(engine, r'\bProcess\(\)|posix_spawn|NSTask|IOUSB|\bsocket\(|BulkLink|GogglesConnection|Duml'),
         set()),
        ('windows-app stays above raw WinUSB/socket/DUML layers',
         files_matching(windows, r'WinUsb|sgl_(usb|link|node)|\bsocket\(|BulkLink|GogglesConnection|Duml'),
         set()),
        ('windows-app Process() confined to CaptureHelper.swift & EngineProcess.swift',
         files_matching(windows, r'\bProcess\(\)|CreateProcess|ShellExecute'),
         {'CaptureHelper.swift', 'EngineProcess.swift'}),
        ('windows-app/ui stays completely isolated from USB/adb/Process',
         files_matching('windows-app/ui/Sources', r'Process|Goggles(USB|Deploy|Stream|Session)|adb'),
         set()),
        ('linux-app stays above raw libusb/socket/DUML layers',
         files_matching('linux-app/Sources', r'sgl_linux_usb_|\bsocket\(|BulkLink|GogglesConnection|Duml'),
         set()),
        ('linux-app Process() confined to LinuxCaptureSource.swift',
         files_matching('linux-app/Sources', r'\bProcess\(\)'),
         {'LinuxCaptureSource.swift'}),
    ]

    failures = []
    for label, got, want in checks:
        if got != want:
            failures.append(f'FAIL {label}: expected {sorted(want)}, got {sorted(got)}')
    if failures:
        for line in failures:
            print(line, file=sys.stderr)
        sys.exit(1)
    print(f'PASS safety boundaries ({len(checks)} checks)')


def check_receiver_checksums() -> None:
    dist = ROOT / 'goggles-mods' / 'dist'
    sums = dist / 'SHA256SUMS.txt'
    if not sums.is_file():
        sys.exit(f'FAIL missing {sums}')
    checked = 0
    for raw in sums.read_text(encoding='utf-8').splitlines():
        line = raw.strip()
        if not line:
            continue
        expected, name = line.split(None, 1)
        name = name.lstrip('*')
        target = dist / name
        if not target.is_file():
            sys.exit(f'FAIL missing receiver binary: {target}')
        actual = hashlib.sha256(target.read_bytes()).hexdigest()
        if actual != expected.lower():
            sys.exit(f'FAIL checksum mismatch for {name}: {actual} != {expected}')
        checked += 1
    if checked == 0:
        sys.exit('FAIL SHA256SUMS.txt had no entries')
    print(f'PASS receiver SHA-256 ({checked} files)')


def check_assets() -> None:
    required = [
        ROOT / 'VERSION',
        ROOT / 'assets' / 'community.json',
        ROOT / 'assets' / 'analog_channel_builtin.json',
        ROOT / 'assets' / 'analog_channel_builtin.json.sig',
    ]
    for path in required:
        if not path.is_file() or path.stat().st_size == 0:
            sys.exit(f'FAIL missing or empty asset: {path.relative_to(ROOT)}')
    if (ROOT / 'assets' / 'analog_channel_builtin.json.sig').stat().st_size != 64:
        sys.exit('FAIL assets/analog_channel_builtin.json.sig must be 64 bytes (Ed25519)')
    i18n_files = list((ROOT / 'assets' / 'i18n').glob('*.json'))
    if len(i18n_files) < 14:
        sys.exit(f'FAIL expected 14 i18n JSON files in assets/i18n, found {len(i18n_files)}')
    print(f'PASS shipped assets ({len(required)} core files + {len(i18n_files)} i18n languages)')


def main() -> int:
    check_boundaries()
    check_receiver_checksums()
    check_assets()
    return 0


if __name__ == '__main__':
    sys.exit(main())
