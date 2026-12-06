#!/usr/bin/env python3 -I
"""G3: git mv every lib/test file the G1 move map assigns to orbital_review / orbital_cadence, write rename maps.

Run from the workspace root after `mix orbital.new_package orbital_review ...` and `orbital_cadence`.
Files keep their module names and relative paths; the rename is R3's job.
Also moves OrbitalDynamics.ReviewServices (U3 implementation) into orbital_review.
"""
import os, re, subprocess
SRC = "packages/orbital_dynamics"
m = open("refactor/analysis/campaign_move_map.exs").read()
PK = {"review": "orbital_review", "cadence": "orbital_cadence"}
def mv(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    subprocess.check_call(["git", "mv", src, dst])
def pairs(top, key):
    body = m[m.index(f"  {top}: %{{"):]
    i = body.index(f"    {key}: ["); j = body.index("\n    ]", i)
    return re.findall(r'\{"([\w.]+)", "([\w.]+)"\}', body[i:j])
for T, pkg in PK.items():
    DST = f"packages/{pkg}"
    libs = sorted(f for f, t in re.findall(r'^    "([^"]+\.exs?)" => :(\w+),?$', m, re.M) if t == T)
    tests = sorted(f for f, a, b in re.findall(r'^    "([^"]+)" => \{:(\w+), :(\w+)\}', m, re.M) if a == T)
    for f in libs: mv(f"{SRC}/lib/{f}", f"{DST}/lib/{f}")
    for f in tests: mv(f"{SRC}/test/{f}", f"{DST}/test/{f}")
    # non-.ex companions read at compile time by moved modules (the map lists only .ex/.exs)
    if T == "review":
        d = "orbital_dynamics/contracts/timeline_feedback_report_spec"
        for fn in sorted(os.listdir(f"{SRC}/lib/{d}")):
            if fn.endswith(".schema.json"): mv(f"{SRC}/lib/{d}/{fn}", f"{DST}/lib/{d}/{fn}")
    print(pkg, len(libs), "lib,", len(tests), "tests")
    ren = pairs("renames", T) + pairs("test_renames", T)
    if T == "review":
        mv(f"{SRC}/lib/orbital_dynamics/review_services.ex", f"{DST}/lib/orbital_dynamics/review_services.ex")
        ren.append(("OrbitalDynamics.ReviewServices", "Orbital.Review.ReviewServices"))
    path = f"refactor/renames/{pkg}.exs"
    old = ""
    if os.path.exists(path):
        old = open(path).read()
    if T == "cadence":
        # keep F8's file; only add pairs missing from it
        missing = [(a, b) for a, b in ren if f'"{a}"' not in old]
        if missing:
            body = old.rstrip()
            assert body.endswith("]")
            body = body[:-1].rstrip() + ",\n" + ",\n".join(f'  {{"{a}", "{b}"}}' for a, b in missing) + "\n]\n"
            open(path, "w").write(body)
        print("cadence renames added:", len(missing))
    else:
        with open(path, "w") as fh:
            fh.write("# Recorded by G3 from refactor/analysis/campaign_move_map.exs; applied by the rename barrier (R3).\n# Every module (lib and test) moved into orbital_review is listed explicitly.\n[\n")
            fh.write(",\n".join(f'  {{"{a}", "{b}"}}' for a, b in ren))
            fh.write("\n]\n")
        print(len(ren), "renames")
