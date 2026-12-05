#!/usr/bin/env python3 -I
"""C4: point callers of the moved CandidateDiffContracts functions at the new generic modules
and rename CandidateRefreshScopedContextContracts -> ScopedContextFieldContracts."""
import os, re
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "packages", "orbital_dynamics", "lib")
CHANGE = ["validate_semantic_change_details", "validate_changed_fields"]
WINDOW = ["validate_optional_source_window_lineage", "validate_source_window_lineage", "validate_optional_source_window"]
for dp, _, fs in os.walk(ROOT):
    for fn in fs:
        if not fn.endswith(".ex"):
            continue
        p = os.path.join(dp, fn)
        t = o = open(p).read()
        t = t.replace("CandidateRefreshScopedContextContracts", "ScopedContextFieldContracts")
        if not p.endswith(("candidate_diff_contracts.ex",)):
            for names, mod in ((CHANGE, "ChangeFieldContracts"), (WINDOW, "SourceWindowLineageContracts")):
                for n in names:
                    t = re.sub(r"\bCandidateDiffContracts\.%s\b" % n, mod + "." + n, t)
        if t != o:
            open(p, "w").write(t)
            print("rewrote", os.path.relpath(p, ROOT))
