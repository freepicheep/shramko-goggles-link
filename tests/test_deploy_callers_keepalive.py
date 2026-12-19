"""Gate-5 review (major): every entry point that calls deploy() starts the goggles' watchdog (take_guard), and
since defect D the watchdog acts when no keep-alive comes (90 s before the first one, 45 s after the last).
So every caller of deploy() must install deadman's KeepAlive, and its stream loop must mark progress."""
import ast
import types
from pathlib import Path

import deadman

REPO = Path(__file__).resolve().parents[1]
SKIP = {'tests', '.git', 'build', 'dist', '.venv', 'venv', '__pycache__'}


def _deploy_callers():
    out = []
    for p in REPO.rglob('*.py'):
        if SKIP & set(p.relative_to(REPO).parts):
            continue
        tree = ast.parse(p.read_text(encoding='utf-8'))
        for fn in ast.walk(tree):
            if not isinstance(fn, ast.FunctionDef) or fn.name == 'deploy':
                continue
            for n in ast.walk(fn):
                if isinstance(n, ast.Call):
                    f = n.func
                    name = f.attr if isinstance(f, ast.Attribute) else getattr(f, 'id', '')
                    if name == 'deploy':
                        out.append((p, fn))
                        break
    return out


def _calls(fn, attr):
    return any(isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) and n.func.attr == attr
               and getattr(n.func.value, 'id', '') == 'deadman' for n in ast.walk(fn))


def test_every_deploy_caller_installs_the_keepalive():
    callers = _deploy_callers()
    names = {(p.name, fn.name) for p, fn in callers}
    assert ('goggles_link_mac.py', 'main') in names and ('deploy_goggles3.py', 'main') in names
    assert ('goggles_link_linux.py', 'run') in names
    # the Windows launcher's main() installs it and then calls stream_rounds(), which calls deploy()
    covered = {p for p, fn in callers if _calls(fn, 'install')}
    covered |= {p for p, _ in callers if any(_calls(f, 'install') for f in ast.walk(ast.parse(
        p.read_text(encoding='utf-8'))) if isinstance(f, ast.FunctionDef) and f.name == 'main')}
    missing = [f'{p.name}:{fn.name}' for p, fn in callers if p not in covered]
    assert not missing, f'deploy() without deadman.install (the watchdog acts ~90 s in): {missing}'


def test_mac_and_cli_stream_through_run_stream():
    for p, fn in _deploy_callers():
        if p.name in ('goggles_link_mac.py', 'goggles_link_linux.py', 'deploy_goggles3.py'):
            assert _calls(fn, 'install'), f'{p.name}:{fn.name} deploys without deadman.install'
            assert _calls(fn, 'run_stream'), f'{p.name}:{fn.name} streams without progress marks'


def test_run_stream_marks_progress_from_stats_and_quiet_steps(monkeypatch):
    marks = []
    monkeypatch.setattr(deadman, 'progress', lambda: marks.append(1))
    seen = {}

    def run(args):
        seen['args'] = args
        args.on_stats('stats line')
        args.on_progress()
        return {'sent': 3, 'shown': 2}

    lines = []
    fake = types.SimpleNamespace(utf8_line_output=lambda: None,
                                 parse_args=lambda argv: types.SimpleNamespace(on_stats=lines.append, argv=argv),
                                 run=run)
    total = deadman.run_stream(fake, ['--source', 'test'])
    assert total == {'sent': 3, 'shown': 2}
    assert lines == ['stats line']
    assert len(marks) == 2
    assert seen['args'].argv == ['--source', 'test']


def test_marking_log_marks_progress(monkeypatch):
    marks = []
    monkeypatch.setattr(deadman, 'progress', lambda: marks.append(1))
    got = []
    deadman.marking(got.append)('step 3')
    assert got == ['step 3'] and marks == [1]
