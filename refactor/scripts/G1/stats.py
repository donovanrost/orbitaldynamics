#!/usr/bin/env python3 -I
"""G1: sizes (files/lines) and package dependency rows per target, from campaign_move_map.exs
(needs the elixir `Code.eval_file` of the map, so it shells out to elixir for a JSON dump)."""
import collections, json, pathlib, re, subprocess, sys
REPO = pathlib.Path(__file__).resolve().parents[3]
PKG = REPO / "packages/orbital_dynamics"
MAP = REPO / "refactor/analysis/campaign_move_map.exs"
code = f'''
{{m, _}} = Code.eval_file("{MAP}")
IO.puts(Enum.map_join(m.paths, "\\n", fn {{k, v}} -> "L\\t" <> k <> "\\t" <> to_string(v) end))
IO.puts(Enum.map_join(m.tests, "\\n", fn {{k, {{a, b}}}} -> "T\\t" <> k <> "\\t" <> to_string(a) <> "\\t" <> to_string(b) end))
'''
out = subprocess.run(["elixir", "-e", code], capture_output=True, text=True, check=True).stdout.splitlines()
lib, tests = {}, {}
for l in out:
    p = l.split("\t")
    if p[0] == "L": lib[p[1]] = p[2]
    elif p[0] == "T": tests[p[1]] = (p[2], p[3])
def n(path): return sum(1 for _ in open(path, errors="replace"))
sz = collections.defaultdict(lambda: [0, 0, 0, 0])
for f, t in lib.items():
    sz[t][0] += 1; sz[t][1] += n(PKG / "lib" / f)
for f, (t, _) in tests.items():
    sz[t][2] += 1; sz[t][3] += n(PKG / "test" / f)
print("target        lib files  lib lines  test files  test lines")
for t, (a, b, c, d) in sorted(sz.items()):
    print(f"{t:18s} {a:6d} {b:10d} {c:8d} {d:11d}")
# namespace deps
ROOT = {"Artifact": "orbital_artifact", "Lineage": "orbital_lineage", "Assurance": "orbital_assurance",
        "Foundation": "orbital_foundation", "Astro": "orbital_astro", "Events": "orbital_events",
        "OrbitData": "orbital_orbit_data", "Optimization": "orbital_optimization",
        "MissionAnalysis": "orbital_mission_analysis", "Reflector": "orbital_reflector",
        "MissionReference": "orbital_mission_reference", "MissionVerification": "orbital_mission_verification",
        "Governance": "orbital_governance", "Activity": "orbital_activity", "Timeline": "orbital_timeline",
        "Link": "orbital_link", "Resources": "orbital_resources", "Contacts": "orbital_contacts",
        "Studies": "orbital_studies", "PropagatorsNx": "orbital_propagators_nx", "Evidence": "orbital_evidence",
        "Bench": "orbital_bench"}
def deps(paths, base):
    c = collections.Counter()
    for f in paths:
        for m in re.finditer(r"\bOrbital\.([A-Z][A-Za-z0-9]*)", (base / f).read_text(errors="replace")):
            if m.group(1) in ROOT: c[ROOT[m.group(1)]] += 1
    return c
for t in ("campaign_evidence", "campaign", "replanning", "review", "cadence"):
    d = deps([f for f, x in lib.items() if x == t], PKG / "lib")
    td = deps([f for f, (x, _) in tests.items() if x == t], PKG / "test")
    print(t, "lib uses:", dict(d.most_common()))
    print(t, "test uses (hard-assigned tests):", dict(td.most_common()))
