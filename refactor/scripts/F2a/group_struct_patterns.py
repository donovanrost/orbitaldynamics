#!/usr/bin/env python3
"""F2a: rewrite `%Activity{core: .., facet_field: ..}` patterns in tests into nested facet patterns
(`%Activity{core: .., resource: %{fuel_margin: ..}}`). Synonym keys are mapped to their canonical field.
Usage: python3 -I refactor/scripts/F2a/group_struct_patterns.py FILE...
"""
import json, re, sys

table = json.load(open("refactor/scripts/F2a/field_table.json"))
loc = {}
for name, (facet, _k, _n, _a, syns) in table.items():
    loc[name] = (facet, name)
    for s in syns:
        loc[s] = (facet, name)
loc["attitude_mode"] = ("thermal_pointing", "pointing_mode")


def split_top(body):
    parts, depth, cur, instr = [], 0, "", False
    i = 0
    while i < len(body):
        c = body[i]
        if instr:
            cur += c
            if c == "\\":
                cur += body[i + 1]
                i += 1
            elif c == '"':
                instr = False
        elif c == '"':
            instr = True
            cur += c
        elif c in "([{":
            depth += 1
            cur += c
        elif c in ")]}":
            depth -= 1
            cur += c
        elif c == "," and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += c
        i += 1
    if cur.strip():
        parts.append(cur)
    return parts


def find_close(src, start):
    depth, instr, i = 0, False, start
    while i < len(src):
        c = src[i]
        if instr:
            if c == "\\":
                i += 1
            elif c == '"':
                instr = False
        elif c == '"':
            instr = True
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ValueError


for path in sys.argv[1:]:
    src = open(path).read()
    out, pos, changed = "", 0, 0
    for m in re.finditer(r"%Activity\{", src):
        if m.start() < pos:
            continue
        open_i = m.end() - 1
        close_i = find_close(src, open_i)
        body = src[open_i + 1 : close_i]
        parts = split_top(body)
        core, facets = [], {}
        for p in parts:
            km = re.match(r"\s*([a-z_]+\??):\s*(.*)$", p, re.S)
            if km and km.group(1) in loc:
                facet, name = loc[km.group(1)]
                facets.setdefault(facet, {})[name] = km.group(2).strip()
            else:
                core.append(p.strip())
        if not facets:
            continue
        items = list(core)
        for facet, kv in facets.items():
            items.append("%s: %%{%s}" % (facet, ", ".join("%s: %s" % (k, v) for k, v in kv.items())))
        out += src[pos : m.start()] + "%Activity{" + ", ".join(items) + "}"
        pos = close_i + 1
        changed += 1
    out += src[pos:]
    open(path, "w").write(out)
    print(path, changed)
