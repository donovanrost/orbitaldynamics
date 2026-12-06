#!/usr/bin/env python3 -I
"""F8 step 2f: in Elixir test/support map literals, a map holding `"schema_contract" => "x.v(N+1)"`
(x bumped) together with `"schema_version" => N` (same map, same nesting level) gets
`"schema_version" => N+1`.  Also the atom-key forms.  Usage: bump_literals_ex2.py LIST_FILE [DIR...]"""
import os, re, subprocess, sys
ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
new = {}
for line in open(sys.argv[1]).read().split():
    m = re.match(r"(.+)\.v(\d+)\.schema\.json$", line)
    if m: new[f"{m.group(1)}.v{int(m.group(2)) + 1}"] = int(m.group(2)) + 1
dirs = sys.argv[2:] or ["packages"]
CON = re.compile(r'(?:"schema_contract"\s*=>|schema_contract:)\s*"([a-z_0-9]+\.v\d+)"')
KEY = re.compile(r'"([a-z_0-9]+)"\s*=>')
PLN = re.compile(r'(?:"planner"\s*=>|planner:)\s*"campaign_planner\.v([123])"')
ART = re.compile(r'(?:"artifact_type"\s*=>|artifact_type:)\s*"candidate_refresh"')
VER = re.compile(r'(?:"schema_version"\s*=>|schema_version:)\s*(\d+)')
def process(text):
    # tokenise: strings, comments, brackets
    i, n = 0, len(text)
    stack = []  # frames: dict(start, contract, versions[(s,e,v)])
    edits = []
    while i < n:
        c = text[i]
        if stack:
            m = CON.match(text, i)
            if m and (i == 0 or not (text[i-1].isalnum() or text[i-1] == '_')):
                stack[-1]["contract"] = m.group(1); i = m.end(); continue
            m = KEY.match(text, i)
            if m and (i == 0 or not (text[i-1].isalnum() or text[i-1] == '_')):
                stack[-1]["keys"].add(m.group(1))
            m = PLN.match(text, i)
            if m and (i == 0 or not (text[i-1].isalnum() or text[i-1] == '_')):
                stack[-1]["planner"] = m.group(1); i = m.end(); continue
            m = ART.match(text, i)
            if m and (i == 0 or not (text[i-1].isalnum() or text[i-1] == '_')):
                stack[-1]["art"] = True; i = m.end(); continue
            m = VER.match(text, i)
            if m and (i == 0 or not (text[i-1].isalnum() or text[i-1] == '_')):
                stack[-1]["vers"].append((m.start(1), m.end(1), int(m.group(1)))); i = m.end(); continue
        if c == '#':
            j = text.find('\n', i); i = n if j < 0 else j; continue
        if text.startswith('"""', i):
            j = text.find('"""', i + 3); i = n if j < 0 else j + 3; continue
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == '\\' else 1
            i = j + 1; continue
        if c in '{[(':
            stack.append({"s": i, "contract": None, "vers": [], "planner": None, "art": False, "keys": set()}); i += 1; continue
        if c in '}])':
            fr = stack.pop() if stack else None
            if fr and fr["contract"] is None and fr["planner"]:
                for s_, e_, v_ in fr["vers"]:
                    if v_ == int(fr["planner"]): edits.append((s_, e_, str(v_ + 1)))
            elif fr and fr["contract"] is None and not fr["art"]:
                k = fr["keys"]
                for s_, e_, v_ in fr["vers"]:
                    if (v_ == 1 and "plan_id" in k and "planner" not in k) or (v_ == 2 and "repair_metadata" in k) \
                       or (v_ == 3 and k & {"branches", "strategy_policy", "recommendation"} and "repair_metadata" not in k):
                        edits.append((s_, e_, str(v_ + 1)))
            if fr and fr["contract"] is None and fr["art"]:
                for s_, e_, v_ in fr["vers"]:
                    if v_ == 1: edits.append((s_, e_, "2"))
            if fr and fr["contract"] in new:
                for s, e, v in fr["vers"]:
                    if v == new[fr["contract"]] - 1: edits.append((s, e, str(new[fr["contract"]])))
            i += 1; continue
        i += 1
    for s, e, v in sorted(edits, reverse=True):
        text = text[:s] + v + text[e:]
    return text, len(edits)
tot = 0
for top in dirs:
    for d, dn, fs in os.walk(os.path.join(ROOT, top)):
        dn[:] = [x for x in dn if x not in {"_build", "deps", "node_modules"}]
        if "/lib" in d.replace(ROOT, "") and "/test" not in d: continue
        for f in fs:
            if f.endswith((".ex", ".exs")):
                p = os.path.join(d, f); t = open(p).read()
                if "schema_version" not in t: continue
                u, c = process(t)
                if c: open(p, "w").write(u); tot += c
print("edits", tot)
