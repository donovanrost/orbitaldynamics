#!/usr/bin/env python3 -I
"""G3b: git mv every lib/test file the G1 move map assigns to orbital_campaign / orbital_replanning.

Run from the workspace root after `mix orbital.new_package orbital_campaign ...` and `orbital_replanning ...`
(and after deleting their placeholder lib/orbital/*.ex modules). Files keep module names and relative paths;
the rename is R3's job. Replayable: skips files that are already moved.

Tests that load dynamics-only test support (`TestSupport`, `support.exs`, the strategy fixture) or call
Schema/Contracts validators stay in orbital_dynamics (listed in KEEP_TESTS logic below).
Also writes refactor/renames/orbital_{campaign,replanning}.exs from the move map.
"""
import os, re, subprocess
SRC = "packages/orbital_dynamics"
m = open("refactor/analysis/campaign_move_map.exs").read()
PK = {"campaign": "orbital_campaign", "replanning": "orbital_replanning"}
SUPPORT = ["TestSupport", "StrategyRecommendationPressureEventsFixture", "support.exs", "Validation.CandidateRefresh", "OrbitalDynamics.Schema", "OrbitalDynamics.Contracts"]
def mv(src, dst):
    if not os.path.exists(src):
        assert os.path.exists(dst), src
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    subprocess.check_call(["git", "mv", src, dst])
def pairs(top, key):
    body = m[m.index(f"  {top}: %{{"):]
    i = body.index(f"    {key}: ["); j = body.index("\n    ]", i)
    return re.findall(r'\{"([\w.]+)", "([\w.]+)"\}', body[i:j])
allpaths = dict(re.findall(r'^    "([^"]+\.exs?)" => :(\w+),?$', m, re.M))
kept = []
for T, pkg in PK.items():
    DST = f"packages/{pkg}"
    libs = sorted(f for f, t in allpaths.items() if t == T)
    tests = sorted(f for f, a, b in re.findall(r'^    "([^"]+)" => \{:(\w+), :(\w+)\}', m, re.M) if a == T and f.endswith("_test.exs"))
    for f in libs: mv(f"{SRC}/lib/{f}", f"{DST}/lib/{f}")
    # non-.ex companions (read at compile time) follow the owner of the .ex files in their directory
    for root, _, files in os.walk(f"{SRC}/lib"):
        for fn in files:
            if fn.endswith(".ex"): continue
            rel = os.path.relpath(root, f"{SRC}/lib")
            owners = {allpaths.get(os.path.join(rel, g)) for g in os.listdir(f"{DST}/lib/{rel}")} if os.path.isdir(f"{DST}/lib/{rel}") else set()
            if T in owners: mv(f"{root}/{fn}", f"{DST}/lib/{rel}/{fn}")
    moved_tests = []
    for f in tests:
        p = f"{SRC}/test/{f}"
        if os.path.exists(p) and any(s in open(p).read() for s in SUPPORT):
            kept.append(f); continue
        mv(p, f"{DST}/test/{f}"); moved_tests.append(f)
    print(pkg, len(libs), "lib,", len(moved_tests), "tests")
    camel = lambda f: "".join(w.capitalize() for w in os.path.basename(f)[:-4].split("_"))
    skip = {camel(f) for f in kept}
    ren = pairs("renames", T) + [(a, b) for a, b in pairs("test_renames", T) if a.split(".")[-1] not in skip]
    ren += {"campaign": [("OrbitalDynamics.Campaign.ArtifactCatalog", "Orbital.Campaign.ArtifactCatalog")], "replanning": [("OrbitalDynamics.Replanning", "Orbital.Replanning"), ("OrbitalDynamics.Replanning.ArtifactCatalog", "Orbital.Replanning.ArtifactCatalog")]}[T]
    with open(f"refactor/renames/{pkg}.exs", "w") as fh:
        fh.write(f"# Recorded by G3b from refactor/analysis/campaign_move_map.exs; applied by the rename barrier (R3).\n# Every module (lib and test) moved into {pkg} is listed explicitly.\n[\n")
        fh.write(",\n".join(f'  {{"{a}", "{b}"}}' for a, b in ren))
        fh.write("\n]\n")
print("tests kept in orbital_dynamics (support-bound):", len(kept))
for f in kept: print("  ", f)
