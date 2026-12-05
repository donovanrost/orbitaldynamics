#!/usr/bin/env python3 -I
"""F1 step 1: move Timeline.Activity*/Lifecycle*/facet modules into Activity.* namespaces."""
import os, re, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
PL = os.path.join(ROOT, "packages/orbital_planning/lib/orbital_dynamics")
TL = os.path.join(PL, "timeline")
OLD = "OrbitalDynamics.Timeline."

def snake(name):
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()

moves = {}  # old short name -> (new module, new rel path)
for f in sorted(os.listdir(TL)):
    if not f.endswith(".ex"):
        continue
    stem = f[:-3]
    camel = "".join(p.capitalize() for p in stem.split("_"))
    new = None
    if stem.startswith("activity_"):
        rest = camel[len("Activity"):]
        new = ("OrbitalDynamics.Activity.Normalize." + rest, "activity/normalize/" + snake(rest) + ".ex")
    elif stem in ("optional_activity_input_policy", "invalid_activity_row",
                  "contact_direction_normalization_policy", "provider_contact_normalization_policy",
                  "station_calendar_status_normalization_policy"):
        rest = camel.replace("OptionalActivityInputPolicy", "OptionalInputPolicy").replace("InvalidActivityRow", "InvalidRow")
        new = ("OrbitalDynamics.Activity.Normalize." + rest, "activity/normalize/" + snake(rest) + ".ex")
    elif stem in ("station_calendar_context", "throughput_context", "provider_result",
                  "command_window_context", "execution_uncertainty_context"):
        new = ("OrbitalDynamics.Activity.Facet." + camel, "activity/facet/" + stem + ".ex")
    elif stem.startswith("lifecycle_state_summary_spec"):
        pass
    elif stem.startswith("lifecycle_") or stem == "invalid_lifecycle_state_input_policy":
        rest = camel.replace("InvalidLifecycleStateInputPolicy", "InvalidStateInputPolicy")
        if rest.startswith("Lifecycle"):
            rest = rest[len("Lifecycle"):]
        new = ("OrbitalDynamics.Activity.Lifecycle." + rest, "activity/lifecycle/" + snake(rest) + ".ex")
    if new:
        moves[camel] = new

# only files that are actually flat .ex files in timeline/ (spec dirs are untouched)
for camel, (mod, rel) in moves.items():
    src = os.path.join(TL, snake(camel) + ".ex")
    if not os.path.exists(src):
        src = None
        for f in os.listdir(TL):
            if f.endswith(".ex") and "".join(p.capitalize() for p in f[:-3].split("_")) == camel:
                src = os.path.join(TL, f)
        assert src, camel
    dst = os.path.join(PL, rel)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    subprocess.check_call(["git", "mv", src, dst], cwd=ROOT)

pairs = sorted(((OLD + c, m) for c, (m, _) in moves.items()), key=lambda p: -len(p[0]))
pat = re.compile(r"(?<![A-Za-z0-9_.])(" + "|".join(re.escape(o) for o, _ in pairs) + r")(?![A-Za-z0-9_])")
mp = dict(pairs)
n = 0
for base in ("packages",):
    for dp, dn, fn in os.walk(os.path.join(ROOT, base)):
        dn[:] = [d for d in dn if d not in ("_build", "deps", "node_modules", ".git")]
        for f in fn:
            if not f.endswith((".ex", ".exs")):
                continue
            p = os.path.join(dp, f)
            s = open(p).read()
            t = pat.sub(lambda m: mp[m.group(1)], s)
            if t != s:
                open(p, "w").write(t); n += 1
print("moved", len(moves), "rewrote", n)
for c, (m, r) in sorted(moves.items()):
    print(OLD + c, "->", m)
