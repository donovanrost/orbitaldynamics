#!/usr/bin/env python3 -I
"""G4a: move leftover orbital_dynamics modules, mix tasks and tests to their owning packages.

Module names are unchanged (R3 renames them); only the mix tasks are renamed now. Replayable on a
checkout that still has the files in orbital_dynamics. Run from anywhere.
"""
import pathlib, re, subprocess

root = pathlib.Path(__file__).resolve().parents[3]
pk = root / 'packages'

def git_mv(src, dst):
    if not src.exists():
        return  # already moved, or no such file (e.g. a task without its own test)
    dst.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['git', 'mv', str(src), str(dst)], cwd=root, check=True)

dyn = pk / 'orbital_dynamics'

# (source relative to orbital_dynamics, target package, target relative path)
moves = []

# Needs dynamics' study_results/ fixtures through OrbitalDynamics.Validation.BenchmarkFixtures.
stay = {'test/orbital_dynamics/benchmark/study/report_test.exs'}

def move_tree(rel, pkg, new_rel=None):
    src = dyn / rel
    if src.is_dir():
        for f in sorted(p for p in src.rglob('*') if p.is_file()):
            if str(f.relative_to(dyn)) in stay:
                continue
            moves.append((f.relative_to(dyn), pkg, f.relative_to(dyn)))
    else:
        moves.append((pathlib.Path(rel), pkg, pathlib.Path(new_rel or rel)))

# Benchmarks
move_tree('lib/orbital_dynamics/benchmark', 'orbital_bench')
move_tree('lib/orbital_dynamics/benchmark.ex', 'orbital_bench')
move_tree('lib/orbital_dynamics/operational_scale.ex', 'orbital_bench')
move_tree('test/orbital_dynamics/benchmark', 'orbital_bench')
move_tree('test/orbital_dynamics/benchmark_test.exs', 'orbital_bench')
move_tree('test/orbital_dynamics/operational_scale_test.exs', 'orbital_bench')

# Study manifest field reference (an artifact of the studies package)
for n in ['field_reference', 'field_reference_checks', 'field_reference_spec']:
    move_tree(f'lib/orbital_dynamics/schema/study_manifest/{n}.ex', 'orbital_studies')

# Study result extension that adds campaign sections
move_tree('lib/orbital_dynamics/study_result_artifact/dynamics_extension.ex', 'orbital_campaign')

# Mix tasks: (old task, new task, package)
tasks = [
    ('benchmark', 'orbital.bench.propagation', 'orbital_bench'),
    ('benchmark.report', 'orbital.bench.propagation.report', 'orbital_bench'),
    ('study.benchmark', 'orbital.bench.study', 'orbital_bench'),
    ('study.benchmark.report', 'orbital.bench.study.report', 'orbital_bench'),
    ('study.run', 'orbital.studies.run', 'orbital_studies'),
    ('study.demo', 'orbital.studies.demo', 'orbital_studies'),
    ('campaign.lint', 'orbital.replanning.lint', 'orbital_replanning'),
    ('campaign.run', 'orbital.replanning.run', 'orbital_replanning'),
]
# campaign task tests need the studies/ request files of orbital_dynamics and stay there.
stay_tests = {'campaign.lint', 'campaign.run'}

for old, new, pkg in tasks:
    moves.append((pathlib.Path(f'lib/mix/tasks/orbital_dynamics.{old}.ex'), pkg,
                  pathlib.Path(f'lib/mix/tasks/{new}.ex')))
    if old not in stay_tests:
        moves.append((pathlib.Path(f'test/mix/tasks/orbital_dynamics.{old}_test.exs'), pkg,
                      pathlib.Path(f'test/mix/tasks/{new}_test.exs')))

for src, pkg, dst in moves:
    git_mv(dyn / src, pk / pkg / dst)
print('moved', len(moves), 'files')

# ---- task name / module rewrites ---------------------------------------------------------------
def camel(name):
    return '.'.join(''.join(w.capitalize() for w in part.split('_')) for part in name.split('.'))

pairs = sorted(tasks, key=lambda t: -len(t[0]))
rules = []
for old, new, _ in pairs:
    rules.append((re.compile(r'(mix |Mix\.Task\.\w+\("|`)orbital_dynamics\.' + re.escape(old) + r'(?![\w.]|\.[a-z])'),
                  lambda m, new=new: m.group(1) + new))
    rules.append((re.compile(r'Mix\.Tasks\.OrbitalDynamics\.' + re.escape(camel(old)) + r'(?![\w])'),
                  lambda m, new=new: 'Mix.Tasks.' + camel(new)))

skip_dirs = {'_build', 'deps', '.git', 'node_modules'}
exts = {'.ex', '.exs', '.md', '.json', '.txt'}
changed = []
for f in root.rglob('*'):
    if not f.is_file() or f.suffix not in exts:
        continue
    parts = set(f.relative_to(root).parts)
    if parts & skip_dirs:
        continue
    rel = str(f.relative_to(root))
    if rel.startswith('refactor/nodes/') or rel.startswith('refactor/scripts/') or rel.startswith('refactor/analysis/') \
            or rel.startswith('refactor/renames/') or rel in ('refactor/DECISIONS.md', 'refactor/oracle_expected.md', 'refactor/BUGS.md'):
        continue
    try:
        s = f.read_text()
    except UnicodeDecodeError:
        continue
    n = s
    for rx, fn in rules:
        n = rx.sub(fn, n)
    if n != s:
        f.write_text(n)
        changed.append(rel)
print('rewrote task names in', len(changed), 'files')
for c in changed:
    print('  ', c)
