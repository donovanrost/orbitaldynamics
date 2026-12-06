#!/usr/bin/env python3 -I
"""F8 step 2b: in JSON fixtures, set `schema_version` to the new version on every object whose
`schema_contract` is a bumped contract (`name.v(N+1)`) and whose `schema_version` is still N.
Text-level edit (formatting preserved).  Usage: bump_schema_version_json.py LIST_FILE
"""
import os, re, subprocess, sys
ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
new = {}
for line in open(sys.argv[1]).read().split():
    m = re.match(r"(.+)\.v(\d+)\.schema\.json$", line)
    if m: new[f"{m.group(1)}.v{int(m.group(2)) + 1}"] = int(m.group(2)) + 1
# Artifacts that carry no schema_contract are recognised by signature: (key, value or None) -> (old, new)
SIGNATURES = [
    (('"study_id"', None), ('"execution_report"', None), 1, 2),                 # result_artifact
    (('"planner"', '"campaign_planner.v1"'), None, 1, 2),                      # campaign_plan
    (('"planner"', '"campaign_planner.v2"'), None, 2, 3),                      # campaign_repair
    (('"planner"', '"campaign_planner.v3"'), None, 3, 4),                      # campaign_strategy
    (('"artifact_type"', '"candidate_refresh"'), None, 1, 2),                  # candidate_refresh
]
TOK = re.compile(r'"(?:[^"\\]|\\.)*"|[{}\[\]:,]|[^\s"{}\[\]:,]+')

def fix(text):
    toks = [(m.group(0), m.start(), m.end()) for m in TOK.finditer(text)]
    stack, edits = [], []
    i = 0
    n = len(toks)
    while i < n:
        t, s, e = toks[i]
        if t in "{[":
            stack.append({"c": None, "sv": None, "kv": {}} if t == "{" else None)
        elif t in "}]":
            fr = stack.pop()
            if fr and fr["sv"] and not fr["c"]:
                for a, b, old, newv in SIGNATURES:
                    ok = all(x is None or (x[0] in fr["kv"] and (x[1] is None or fr["kv"][x[0]] == x[1])) for x in (a, b))
                    if ok and fr["sv"][2] == old:
                        edits.append((fr["sv"][0], fr["sv"][1], str(newv)))
                        break
            if fr and fr["c"] in new and fr["sv"] and fr["sv"][2] == new[fr["c"]] - 1:
                edits.append((fr["sv"][0], fr["sv"][1], str(new[fr["c"]])))
        elif t.startswith('"') and i + 2 < n and toks[i + 1][0] == ":" and stack and stack[-1] is not None:
            key = t
            vt, vs, ve = toks[i + 2]
            stack[-1]["kv"][key] = vt
            if key == '"schema_contract"' and vt.startswith('"'):
                stack[-1]["c"] = vt[1:-1]
            elif key == '"schema_version"' and re.fullmatch(r"\d+", vt):
                stack[-1]["sv"] = (vs, ve, int(vt))
        i += 1
    for s, e, v in sorted(edits, reverse=True):
        text = text[:s] + v + text[e:]
    return text, len(edits)

tot = files = 0
for d, dirs, fs in os.walk(os.path.join(ROOT, "packages")):
    dirs[:] = [x for x in dirs if x not in {"_build", "deps", "node_modules", "schemas"}]
    for f in fs:
        if not f.endswith(".json"): continue
        p = os.path.join(d, f)
        t = open(p, encoding="utf-8").read()
        if "schema_version" not in t: continue
        n, c = fix(t)
        if c:
            open(p, "w", encoding="utf-8").write(n); tot += c; files += 1
print("objects fixed", tot, "files", files)
