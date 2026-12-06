#!/usr/bin/env python3 -I
"""G3b U1: retarget V2/V3 entry-point callers from CampaignPlanner to Replanning (idempotent)."""
import glob, re
FN = r"(repair_from_file!|repair!|repair|strategy_from_file!|strategy!|strategy|request_validation_report)(?![\w!?])"
files = [f for pat in ["packages/*/test/**/*.ex*", "packages/*/lib/**/*.ex"] for f in glob.glob(pat, recursive=True) if "/_build/" not in f and "/deps/" not in f]
for f in sorted(files):
    s = open(f).read()
    if "CampaignPlanner" not in s: continue
    t = re.sub(r"\bOrbitalDynamics\.CampaignPlanner\." + FN, r"OrbitalDynamics.Replanning.\1", s)
    t = re.sub(r"(?<![\w."])CampaignPlanner\." + FN, r"Replanning.\1", t)
    if t == s: continue
    uses_rep = re.search(r"(?<![\w.])Replanning\.", t)
    uses_cp = re.search(r"(?<![\w."])CampaignPlanner(?![\w.])\.|(?<![\w.])CampaignPlanner\.(?!\{)", t.replace("alias OrbitalDynamics.CampaignPlanner", ""))
    if uses_rep and "alias OrbitalDynamics.Replanning" not in t:
        if re.search(r"^\s*alias OrbitalDynamics\.CampaignPlanner$", t, re.M):
            t = re.sub(r"^(\s*)alias OrbitalDynamics\.CampaignPlanner$", (r"\1alias OrbitalDynamics.CampaignPlanner\n\1alias OrbitalDynamics.Replanning") if uses_cp else r"\1alias OrbitalDynamics.Replanning", t, count=1, flags=re.M)
        elif re.search(r"alias OrbitalDynamics\.\{[^}]*\bCampaignPlanner\b[^}]*\}", t):
            t = re.sub(r"(alias OrbitalDynamics\.\{)([^}]*)\}", lambda mm: mm.group(1) + mm.group(2).replace("CampaignPlanner", "CampaignPlanner, Replanning" if uses_cp else "Replanning") + "}", t, count=1)
        else:
            print("NEEDS ALIAS:", f)
    open(f, "w").write(t)
    print("updated", f)
