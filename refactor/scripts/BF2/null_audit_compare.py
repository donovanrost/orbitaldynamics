#!/usr/bin/env python3 -I
"""BUG-INT-4 audit, step 3: fields the old validator accepted as null but the spec rejects.

usage: null_audit_compare.py corpus.json old.json [--all]
A field is reported when the spec reports an issue AT the field's path for the null mutation
and the old validator reported none there (messages are not compared: they were reworded). By default only fields the old validator also type-checks (it
rejects the wrong-kind control value at that path) are listed: those were deliberately nullable.
`--all` also lists fields the old validator did not check at all (null or anything passed).
Output: contract, path, class.
"""
import json, sys, collections

corpus = json.load(open(sys.argv[1]))
old = {(r["contract"], r["label"]): r for r in json.load(open(sys.argv[2]))}
show_all = "--all" in sys.argv
rows = {(r["contract"], r["label"]): r for r in corpus}
found = collections.OrderedDict()
for row in corpus:
    if row["kind"] != "null":
        continue
    o = old[(row["contract"], row["label"])]
    here = lambda issues: {m for p, m in issues if p == row["path"]}
    if not here(row["new_issues"]) or here(o["old_issues"]):
        continue
    bad_label = row["label"].replace("null:", "bad:", 1)
    ob = old[(row["contract"], bad_label)]
    checked = bool(here(ob["old_issues"]))
    if checked or show_all:
        found[(row["contract"], row["path"])] = "checked" if checked else "unchecked"
for (c, p), k in found.items():
    print(f"{c}\t{p}\t{k}")
print(f"# {len(found)} fields", file=sys.stderr)
