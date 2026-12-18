# SPDX-License-Identifier: AGPL-3.0-or-later
"""The Swift core (swift-core/) is tested against recordings of this Python. They must be the recordings of the Python
as it is now: a change here that the Swift does not follow has to show up as a failed test.

When this fails: run the script it names, then make `swift test` in swift-core pass again."""
import importlib.util
import json
from pathlib import Path

import pytest

SWIFT = Path(__file__).resolve().parents[1] / 'swift-core'


def script(name):
    spec = importlib.util.spec_from_file_location(name, SWIFT / 'scripts' / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.mark.parametrize('name, folder', [
    ('golden_protocol', 'GogglesProtocolTests'), ('golden_usb', 'GogglesUSBTests'),
    ('golden_deploy', 'GogglesDeployTests'), ('golden_stream', 'GogglesStreamTests')])
def test_recordings_are_current(name, folder):
    golden = SWIFT / 'Tests' / folder / 'Golden'
    for file, document in script(name).documents().items():
        stored = json.loads((golden / file).read_text(encoding='utf-8'))
        assert json.loads(json.dumps(document)) == stored, \
            '%s is out of date: run python3 swift-core/scripts/%s.py' % (file, name)
