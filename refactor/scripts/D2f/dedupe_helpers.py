"""D2f: delete the private helper copies of the operator review modules (identical text only)
and import them from OperatorReview.RowSupport instead."""
import glob, collections, sys, re
sys.path.insert(0, "refactor/scripts/D2f")
from fn_groups import groups

BASE = "packages/orbital_dynamics/lib/orbital_dynamics/operator_review/"
# names that move to RowSupport (public) -> arities; names in DROP are only helpers of those
EXPORT = {"encode_value": 1, "stringify_keys": 1, "review_id": 1, "compact_map": 1, "non_empty_map": 1,
          "first_map": 1, "provider_result_artifact_value": 1, "build_package": 4}
DROP = {"provider_result_values", "provider_result_map_value_keys", "matched_policy_escalation",
        "preferred_approval_rule_match", "policy_escalation_context?"}
POLICY_USERS = {"matched_policy_escalation"}

def runs(src):
    out = []
    for name, s, e, t in groups(src):
        if out and out[-1][0] == name and out[-1][2] + 2 >= s:
            out[-1] = (name, out[-1][1], e, out[-1][3] + "\n" + t)
        else:
            out.append((name, s, e, t))
    return out

files = [f for f in glob.glob(BASE + "*.ex") if not f.endswith(("row_support.ex", "package_builder.ex"))]
cnt = collections.defaultdict(collections.Counter)
for f in files:
    for name, s, e, t in runs(open(f).read()):
        if name in EXPORT or name in DROP:
            cnt[name][t] += 1
canon = {n: c.most_common(1)[0][0] for n, c in cnt.items()}

total = 0
for f in sorted(files):
    src = open(f).read()
    lines = src.split("\n")
    kill = []
    deleted = set()
    for name, s, e, t in runs(src):
        if (name in EXPORT or name in DROP) and t == canon[name] and cnt[name][t] >= 3:
            kill.append((s, e)); deleted.add(name)
    if not kill:
        continue
    for s, e in sorted(kill, reverse=True):
        # drop the clause lines plus one following blank line
        end = e + 1 if e < len(lines) and lines[e].strip() == "" else e
        del lines[s:end]
        total += end - s
    new = "\n".join(lines)
    used = [(n, a) for n, a in EXPORT.items() if n in deleted and re.search(r"\b%s\(" % re.escape(n), new)]
    if "policy_bound" not in new and ("matched_policy_escalation" in deleted):
        pass
    if used:
        imp = "  import OrbitalDynamics.OperatorReview.RowSupport, only: [%s]\n" % ", ".join(
            "%s: %d" % (n, a) for n, a in sorted(used))
        new = re.sub(r"(  @moduledoc false\n\n)", lambda m: m.group(1) + imp + "\n", new, count=1)
    open(f, "w").write(new)
    print(f.split("/")[-1], sorted(deleted))
print("lines removed", total)
