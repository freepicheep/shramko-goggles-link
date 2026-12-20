"""Names and pins of the macOS package (train M, lane m-a). Standard library only.

The zip name carries the package version and the arch, never a candidate or run number, so the file
a tester checked is the file that is published. The core version is the launcher's ``__version__``
(read as text: the launcher is not imported here).

Part of Shramko Goggles Link (AGPL-3.0-or-later).
"""
import os
import re

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
LOCK = os.path.join(ROOT, 'packaging', 'macos', 'deps.lock')
ARCHES = ('arm64', 'x86_64')
VERSION_RE = re.compile(r'(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})')
SHA_RE = re.compile(r'[0-9a-f]{64}')


def core_version(root=ROOT):
    """Version from the repository root VERSION file."""
    with open(os.path.join(root, 'VERSION'), encoding='utf-8') as f:
        text = f.read().strip()
    if not VERSION_RE.fullmatch(text):
        raise ValueError('no <major>.<minor>.<patch> version in VERSION')
    return text


def package_name(version, arch):
    """ShramkoGogglesLink-macOS-<version>-<arch>.zip; anything but x.y.z or a known arch is refused."""
    if not isinstance(version, str) or not VERSION_RE.fullmatch(version):
        raise ValueError(f'package version must be <major>.<minor>.<patch>, got {version!r}')
    if arch not in ARCHES:
        raise ValueError(f'arch must be one of {ARCHES}, got {arch!r}')
    return f'ShramkoGogglesLink-macOS-{version}-{arch}.zip'


def parse_lock(path=LOCK):
    """[{name, arch, url, sha256, member}] from deps.lock. Lines: ``name arch url sha256 member``;
    ``#`` starts a comment. Every url is https, every sha256 is 64 lowercase hex, arch is a known arch
    or ``any``; a bad line raises ValueError (the build stops)."""
    out = []
    with open(path, encoding='utf-8') as f:
        for n, line in enumerate(f, 1):
            line = line.split('#', 1)[0].strip()
            if not line:
                continue
            parts = line.split()
            if len(parts) != 5:
                raise ValueError(f'deps.lock line {n}: want 5 fields, got {len(parts)}')
            name, arch, url, sha, member = parts
            if arch not in (*ARCHES, 'any'):
                raise ValueError(f'deps.lock line {n}: unknown arch {arch!r}')
            if not url.startswith('https://'):
                raise ValueError(f'deps.lock line {n}: url must be https')
            if not SHA_RE.fullmatch(sha):
                raise ValueError(f'deps.lock line {n}: sha256 must be 64 lowercase hex')
            out.append(dict(name=name, arch=arch, url=url, sha256=sha, member=member))
    return out


def deps_for(arch, path=LOCK):
    """The lock entries for one arch (its own plus ``any``); each name exactly once."""
    if arch not in ARCHES:
        raise ValueError(f'arch must be one of {ARCHES}, got {arch!r}')
    got = [d for d in parse_lock(path) if d['arch'] in (arch, 'any')]
    names = [d['name'] for d in got]
    dup = sorted({x for x in names if names.count(x) > 1})
    if dup:
        raise ValueError(f'deps.lock: {", ".join(dup)} listed twice for {arch}')
    return got
