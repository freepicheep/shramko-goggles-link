#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Verify relative Markdown links across top-level READMEs and docs/ (excluding docs/wip/)."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
_LINK = re.compile(r'\[[^\]]*\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"]*")?\s*\)')


def markdown_files() -> list[Path]:
    files = sorted(ROOT.glob('*.md'))
    for sub in ('core', 'mac-app', 'windows-app', 'windows-native', 'goggles-mods'):
        readme = ROOT / sub / 'README.md'
        if readme.is_file():
            files.append(readme)
    docs = ROOT / 'docs'
    if docs.is_dir():
        files += sorted(p for p in docs.rglob('*.md') if 'wip' not in p.relative_to(docs).parts)
    return files


def main() -> int:
    missing = []
    for md in markdown_files():
        text = md.read_text(encoding='utf-8', errors='replace')
        text = re.sub(r'```.*?```', '', text, flags=re.DOTALL)
        for m in _LINK.finditer(text):
            target = m.group(1)
            if re.match(r'^[a-z][a-z0-9+.-]*:', target, re.IGNORECASE) or target.startswith('#'):
                continue
            path = target.split('#', 1)[0].split('?', 1)[0]
            if not path:
                continue
            dest = (ROOT / path.lstrip('/')) if path.startswith('/') else (md.parent / path)
            if not dest.exists():
                missing.append(f'{md.relative_to(ROOT).as_posix()}: {target}')
    if missing:
        for item in missing:
            print(f'MISSING {item}', file=sys.stderr)
        print(f'FAIL {len(missing)} missing relative link(s)', file=sys.stderr)
        return 1
    print('PASS 0 missing relative link(s)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
