#!/usr/bin/env python3 -I
"""P5a: lift the assertions on the top package's capability catalogue out of package tests.

Each statement below is removed from its test file (so the file can move to its package) and
re-asserted in packages/orbital_dynamics/test/orbital_dynamics/capability_catalog_entries_test.exs
(written by hand beside this script)."""
import re, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
T = root/'packages/orbital_dynamics/test/orbital_dynamics'
def indent(l): return len(l) - len(l.lstrip())
def drop(rel, starts):
    f = T/rel; lines = f.read_text().split('\n'); n = 0
    while True:
        k = next((i for i, l in enumerate(lines) if any(x in l for x in starts)), None)
        if k is None: break
        a = k
        while not lines[a].lstrip().startswith('assert'): a -= 1
        b = a
        while b + 1 < len(lines) and lines[b + 1].strip() != '' and indent(lines[b + 1]) > indent(lines[a]): b += 1
        assert b >= k, (rel, a, b, k)
        del lines[a:b + 1]
        if a < len(lines) and lines[a].strip() == '' and a > 0 and lines[a - 1].strip() == '': del lines[a]
        n += 1
    assert n >= 1, rel
    f.write_text('\n'.join(lines))
CAT = ['OrbitalDynamics.capability_catalog']
for rel in ['activity_test.exs', 'communications/contact_allocation_test.exs', 'communications/downlink_link_budget_test.exs',
            'communications/station_calendar_test.exs', 'force_models/atmospheric_drag_test.exs', 'frame_transform_test.exs',
            'propagators/j2_drag_test.exs', 'resource_projection_test.exs', 'resource_state_trace_test.exs',
            'cadence_consumer_conformance_test.exs', 'mission_plan_test.exs']:
    drop(rel, CAT)
drop('timeline_test.exs', ['assert Code.ensure_loaded?(OrbitalDynamics)'])
