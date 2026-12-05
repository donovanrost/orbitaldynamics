#!/usr/bin/env python3 -I
"""BUG-INT-4: add `nullable: true` to the spec fields listed in located.tsv (output of
null_audit_compare.py + locate step), editing only the declaration of the named field.
usage: add_nullable.py <located.tsv>   (run from the workspace `packages/` directory)
Lines of tsv: contract, path, file, field. `min_line:` filters are in OVERRIDE below
(a field name can recur in a file for different objects)."""
import re, sys, os, collections

OVERRIDE_MIN_LINE = {  # (file suffix, field) -> only declarations at/after this line
    ("quality_gate_report_spec/rows.ex", "id"): 100, ("quality_gate_report_spec/rows.ex", "status"): 100,
    ("quality_gate_report_spec/rows.ex", "classification"): 100, ("quality_gate_report_spec/rows.ex", "reason"): 100,
}
OVERRIDE_RANGE = {("candidate_refresh_spec/candidate_refresh_spec.ex", n): (130, 160) for n in
                  ("current_epoch_s", "horizon_starts_at_s", "accepted_snapshot_age_s", "horizon_start_offset_s")}

def edit(path, name, lo=0, hi=10**9):
    lines = open(path).read().split("\n")
    changed = 0
    for i, s in enumerate(lines):
        if not (lo <= i + 1 <= hi) or not re.match(r"\s*field :%s\b" % re.escape(name), s):
            continue
        j = i
        while j < len(lines) and j < i + 6:
            if "nullable: true" in lines[j]:
                break
            m = re.search(r"required: true", lines[j])
            if m:
                lines[j] = lines[j][:m.end()] + ", nullable: true" + lines[j][m.end():]
                changed += 1
                break
            if j > i and re.match(r"\s*(field|def|end)\b", lines[j]):
                break
            j += 1
    open(path, "w").write("\n".join(lines))
    return changed

done = collections.OrderedDict()
for l in open(sys.argv[1]):
    c, p, f, n = l.rstrip("\n").split("\t")
    f = os.path.relpath(f) if f.startswith("/") else "orbital_dynamics/" + f
    done[(f, n)] = 1
total = 0
for (f, n) in done:
    lo, hi = 0, 10**9
    for (suf, name), v in OVERRIDE_MIN_LINE.items():
        if f.endswith(suf) and name == n: lo = v
    for (suf, name), v in OVERRIDE_RANGE.items():
        if f.endswith(suf) and name == n: lo, hi = v
    k = edit(f, n, lo, hi)
    total += k
    print(k, f, n)
print("nullable added:", total)
