#!/usr/bin/env python3
"""F2a: `attitude_*` keys of mission-plan activity maps are now the canonical `pointing_*` keys (DEC-F2a-2)."""
import re
p = "packages/orbital_dynamics/test/orbital_dynamics/study/manifest_test.exs"
lines = open(p).read().split("\n")
out, seen_in_block = [], set()
for line in lines:
    if not line.startswith("    assert "):
        seen_in_block = set()
    new = re.sub(r"\.attitude_(mode|target_id|error_deg|status|model|source|confidence)\b", r".pointing_\1", line)
    if new != line:
        # the pointing_* assertion for the same variable/field may already be there: keep the last value
        key = re.match(r"\s*assert (\w+\.\w+) ==", new).group(1)
        earlier = [i for i, l in enumerate(out) if l.startswith("    assert %s ==" % key)]
        if earlier and out[earlier[-1]] == new:
            continue
        if earlier:
            out[earlier[-1]] = new
            continue
    out.append(new)
import json
table = json.load(open("refactor/scripts/F2a/field_table.json"))
syn = {s for v in table.values() for s in v[4]}
final = []
for line in out:
    m = re.match(r"(\s*)assert (\w+_activity)\.(\w+) == ", line)
    if m and m.group(3) in syn:
        line = "%srefute Map.has_key?(%s, :%s)" % (m.group(1), m.group(2), m.group(3))
    final.append(line)
open(p, "w").write("\n".join(final))
