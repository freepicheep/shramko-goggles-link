# SPDX-License-Identifier: AGPL-3.0-or-later
"""The Swift core (swift-core/) and the Windows program on it (windows-app/) are tested against recordings of this Python. They must be the recordings of the Python
as it is now: a change here that the Swift does not follow has to show up as a failed test.

When this fails: run the script it names, then make `swift test` in that folder pass again."""
import importlib.util
import json
import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def script(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'tests' / 'swift_core' / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.mark.parametrize('name, folder', [
    ('golden_protocol', 'swift-core/Tests/GogglesProtocolTests'), ('golden_usb', 'swift-core/Tests/GogglesUSBTests'),
    ('golden_deploy', 'swift-core/Tests/GogglesDeployTests'), ('golden_stream', 'swift-core/Tests/GogglesStreamTests'),
    ('golden_analog', 'swift-core/Tests/GogglesAnalogTests'),
    ('golden_helper', 'windows-app/Tests/GogglesWindowsTests')])
def test_recordings_are_current(name, folder):
    golden = ROOT / folder / 'Golden'
    for file, document in script(name).documents().items():
        stored = json.loads((golden / file).read_text(encoding='utf-8'))
        assert json.loads(json.dumps(document)) == stored, \
            '%s is out of date: run python3 tests/swift_core/%s.py' % (file, name)


def test_view_recordings_are_current():
    pytest.importorskip('numpy')        # world_screen.py counts with it
    test_recordings_are_current('golden_view', 'swift-core/Tests/GogglesViewTests')


def test_few_files_reach_the_goggles():
    """USB, adb and the receiver's connection. Everything else goes through them, so a review knows where to look."""
    def files(folder, pattern):
        return {p.name for p in (ROOT / folder).rglob('*') if p.suffix in ('.swift', '.c')
                and re.search(pattern, p.read_text(encoding='utf-8'))}

    core, engine, windows = 'swift-core/Sources', 'mac-app/app/Sources/GogglesEngine', 'windows-app/Sources'
    assert files(core, r'import IO(Kit|USBHost)|IOUSB|DeviceRequest') == {'MacUSB.swift'}
    assert files(core, r'WinUsb_|sgl_link_(open|write)\(') == {'CWindowsUSB.c', 'WindowsUSB.swift'}
    assert files(core, r'sgl_libusb0_(load|nodes)\(') == {'LibUSB0.c', 'LibUSB0.swift', 'WindowsUSB.swift'}
    # Windows' drivers are changed in one place, and the program with administrator rights is this one
    assert files(core, r'DiInstallDevice|DiUninstallDevice|ShellExecute') == {'WindowsSetup.c'}
    assert files(core, r'sgl_(install_winusb|remove_node|run_as_administrator)\(') == {'WindowsSetup.c', 'WindowsDriver.swift'}
    # DJI Assistant 2 is only looked for: it may be updating the goggles' firmware
    assert not files(core, r'TerminateProcess|WM_CLOSE|taskkill')
    assert files(core, r'\bProcess\(\)|posix_spawn|NSTask') == {'Adb.swift', 'ChildProcess.swift'}
    assert files(core, r'\bsocket\(') == {'Connection.swift'}
    assert files(core, r'\bConnection\(') == {'ReceiverLink.swift'}
    # service mode is switched on in one place, after the goggles have said who they are
    assert files(core, r'\.serviceModeRequest\(') == {'GogglesConnection.swift'}
    # the Mac's engine names the bus and nothing below it
    assert not files(engine, r'\bProcess\(\)|posix_spawn|NSTask|IOUSB|\bsocket\(|BulkLink|GogglesConnection|Duml')
    # nor the Windows program, which starts one more program: the screen capture. Its window only starts the program
    assert not files(windows, r'WinUsb|sgl_(usb|link|node)|\bsocket\(|BulkLink|GogglesConnection|Duml')
    assert files(windows, r'\bProcess\(\)|CreateProcess|ShellExecute') == {'CaptureHelper.swift', 'EngineProcess.swift'}
    assert not files('windows-app/ui/Sources', r'Process|Goggles(USB|Deploy|Stream|Session)|adb')
