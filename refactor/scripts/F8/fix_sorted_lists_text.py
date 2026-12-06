#!/usr/bin/env python3 -I
"""F8 step 3b: text-level version of fix_checked_in_fixtures.py for JSON files whose formatting must
be preserved: string lists that were sorted before the rename (new `scheduler_handoff` read back as
`cadence_import`) are re-sorted in place.  Usage: fix_sorted_lists_text.py FILE..."""
import re, sys
LIST = re.compile(r'\[(\s*"(?:[^"\\]|\\.)*"(?:\s*,\s*"(?:[^"\\]|\\.)*")+\s*)\]')
ITEM = re.compile(r'"(?:[^"\\]|\\.)*"')
def fix(m):
    body = m.group(1)
    items = ITEM.findall(body)
    if not any("scheduler_handoff" in i for i in items): return m.group(0)
    vals = [i[1:-1] for i in items]
    old = [v.replace("scheduler_handoff", "cadence_import") for v in vals]
    if old != sorted(old) or vals == sorted(vals): return m.group(0)
    it = iter(sorted(items, key=lambda s: s[1:-1]))
    return "[" + ITEM.sub(lambda _: next(it), body) + "]"
for f in sys.argv[1:]:
    t = open(f, encoding="utf-8").read(); u = LIST.sub(fix, t)
    if u != t: open(f, "w", encoding="utf-8").write(u); print("fixed", f)
