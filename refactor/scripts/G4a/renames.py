#!/usr/bin/env python3 -I
"""G4a: record old -> new module names (PLAN namespaces) for everything G4a moved. Merges into
refactor/renames/<pkg>.exs, keeping the list sorted. Not applied (R3)."""
import pathlib, re

root = pathlib.Path(__file__).resolve().parents[3]

# (package, relative file globs under packages/<pkg>, old-prefix -> new-prefix rules)
targets = {
    'orbital_bench': {
        'files': ['lib/orbital_dynamics/benchmark.ex', 'lib/orbital_dynamics/benchmark/**/*.ex',
                  'lib/orbital_dynamics/operational_scale.ex', 'test/orbital_dynamics/benchmark_test.exs',
                  'test/orbital_dynamics/benchmark/**/*.exs', 'test/orbital_dynamics/operational_scale_test.exs'],
        'rules': [('OrbitalDynamics.Benchmark', 'Orbital.Bench.Benchmark'),
                  ('OrbitalDynamics.OperationalScale', 'Orbital.Bench.OperationalScale'),
                  ('OrbitalDynamics.BenchmarkTest', 'Orbital.Bench.BenchmarkTest'),
                  ('OrbitalDynamics.OperationalScaleTest', 'Orbital.Bench.OperationalScaleTest')],
    },
    'orbital_studies': {
        'files': ['lib/orbital_dynamics/schema/study_manifest/*.ex'],
        'rules': [('OrbitalDynamics.Schema.StudyManifest.FieldReference', 'Orbital.Studies.Manifest.FieldReference')],
    },
    'orbital_campaign': {
        'files': ['lib/orbital_dynamics/study_result_artifact/dynamics_extension.ex'],
        'rules': [('OrbitalDynamics.StudyResultArtifact.DynamicsExtension', 'Orbital.Campaign.ResultArtifactExtension')],
    },
}

def modules(path):
    return re.findall(r'^\s*defmodule\s+([A-Za-z0-9_.]+)', path.read_text(), re.M)

for pkg, spec in targets.items():
    new = {}
    for pat in spec['files']:
        for f in sorted((root / 'packages' / pkg).glob(pat)):
            for m in modules(f):
                if not m.startswith('OrbitalDynamics.'):
                    continue
                for old_prefix, new_prefix in sorted(spec['rules'], key=lambda r: -len(r[0])):
                    if m == old_prefix or m.startswith(old_prefix + '.') or m.startswith(old_prefix):
                        # a prefix match on the module name itself (e.g. ...FieldReferenceSpec)
                        new[m] = new_prefix + m[len(old_prefix):]
                        break
    if pkg == 'orbital_bench':
        new['OrbitalDynamics.Benchmark.ArtifactCatalog'] = 'Orbital.Bench.ArtifactCatalog'
    out = root / 'refactor/renames' / f'{pkg}.exs'
    text = out.read_text()
    have = set(re.findall(r'^\s*\{"([^"]+)",', text, re.M))
    add = [(k, v) for k, v in sorted(new.items()) if k not in have]
    if not add:
        continue
    head, _, tail = text.rstrip().rpartition(']')
    head = head.rstrip()
    if not head.endswith(',') and not head.endswith('['):
        head += ','
    body = ',\n'.join(f'  {{"{k}", "{v}"}}' for k, v in add)
    out.write_text(head + '\n  # G4a: modules moved out of orbital_dynamics.\n' + body + '\n]\n')
    print(pkg, len(add), 'new entries')
