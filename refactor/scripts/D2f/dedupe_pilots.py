"""D2f: the same helper dedupe for the two pilot families' ReviewRows modules (texts compared with the
canonical copies of the operator review modules as of the D2f start commit)."""
import re, sys, subprocess
sys.path.insert(0, "refactor/scripts/D2f")
from fn_groups import groups
FAM = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families/"
REF = "packages/orbital_dynamics/lib/orbital_dynamics/operator_review/command_window.ex"
START = sys.argv[1]
ref = subprocess.check_output(["git", "show", START + ":" + REF]).decode()

def runs(src):
    out = []
    for name, s, e, t in groups(src):
        if out and out[-1][0] == name and out[-1][2] + 2 >= s:
            out[-1] = (name, out[-1][1], e, out[-1][3] + "\n" + t)
        else:
            out.append((name, s, e, t))
    return out

canon = {n: t for n, s, e, t in runs(ref)}
NAMES = ["encode_value", "stringify_keys", "review_id", "compact_map", "non_empty_map", "first_map",
         "matched_policy_escalation", "preferred_approval_rule_match", "policy_escalation_context?"
         ]
for f in ["contact_allocation/review_rows.ex", "link_capacity/review_rows.ex"]:
    src = open(FAM + f).read()
    lines = src.split("\n")
    kill, deleted = [], set()
    for name, s, e, t in runs(src):
        if name in NAMES and t == canon.get(name):
            kill.append((s, e)); deleted.add(name)
    for s, e in sorted(kill, reverse=True):
        end = e + 1 if e < len(lines) and lines[e].strip() == "" else e
        del lines[s:end]
    new = "\n".join(lines)
    print(f, sorted(deleted))
    open(FAM + f, "w").write(new)
