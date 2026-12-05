#!/usr/bin/env python3
"""F2a: rewrite `activity.<facet_field>` struct access to `Activity.get(activity, :<facet_field>)`.

Only variables in VARS and only facet fields (canonical or collapsed synonym) are rewritten;
core fields stay struct access. Run from the repo root: python3 -I refactor/scripts/F2a/convert_field_access.py
"""
import json, re, subprocess, sys

table = json.load(open("refactor/scripts/F2a/field_table.json"))
fields = set(table)
for _f, (_facet, _kind, _noun, _aliases, synonyms) in table.items():
    fields.update(synonyms)
VARS = ["activity", "from_artifact"]
pat = re.compile(r"\b(" + "|".join(VARS) + r")\.(" + "|".join(sorted(fields, key=len, reverse=True)) + r")\b(?![(?!])")
files = subprocess.check_output(["git", "ls-files", "packages/orbital_dynamics/test/orbital_dynamics/activity_test.exs"], text=True).split()
total = 0
for path in files:
    src = open(path).read()
    new, n = pat.subn(lambda m: "Activity.get(%s, :%s)" % (m.group(1), m.group(2)), src)
    if n:
        open(path, "w").write(new)
        print(n, path)
        total += n
print("total", total)
