#!/usr/bin/env python3 -I
"""G4b2: move tests that need only one of my packages (+ Orbital.Artifact.Catalog) into it.

Schema.validate_artifact is a pure delegate to Orbital.Artifact.Catalog.validate (see DEC-G4b2-1).
"""
import re, subprocess, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
moves = [
    ('orbital_dynamics/test/orbital_dynamics/timeline_lifecycle_state_test.exs',
     'orbital_timeline/test/orbital/timeline/lifecycle_state_test.exs',
     'OrbitalDynamics.TimelineLifecycleStateTest', 'Orbital.Timeline.LifecycleStateTest'),
    ('orbital_dynamics/test/orbital_dynamics/resource_summary_test.exs',
     'orbital_resources/test/orbital/resources/resource_summary_test.exs',
     'OrbitalDynamics.ResourceSummaryTest', 'Orbital.Resources.ResourceSummaryTest'),
]
for src, dst, old, new in moves:
    s, d = root/'packages'/src, root/'packages'/dst
    if s.exists():
        d.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(['git', 'mv', str(s), str(d)], check=True, cwd=root)
    t = d.read_text()
    t = t.replace('defmodule ' + old + ' ', 'defmodule ' + new + ' ')
    t = re.sub(r'(?m)^\s*alias OrbitalDynamics\.Schema\n', '', t)
    t = t.replace('OrbitalDynamics.Schema.validate_artifact', 'Orbital.Artifact.Catalog.validate')
    t = re.sub(r'(?<![\w.])Schema\.validate_artifact\b', 'Orbital.Artifact.Catalog.validate', t)
    assert 'Schema.' not in t.replace('Orbital.Artifact.Catalog', ''), dst
    d.write_text(t)
