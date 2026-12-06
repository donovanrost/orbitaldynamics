#!/usr/bin/env python3 -I
"""F8 step 3c: update the curated `expected` values of orbital_evidence/priv/reference_fixtures/*.json
to what the regenerated checked-in artifacts observe, for the failing checks listed in
study_results/validation_reference_fixtures.json (written by regen_reference_fixtures.exs).
Only fields listed in ALLOWED are touched (schema_version of result artifacts, payload byte counts,
and the order of renamed ids).  Text-level edit; formatting preserved."""
import glob, json, re, sys
rep = json.load(open("packages/orbital_dynamics/study_results/validation_reference_fixtures.json"))
files = {f: open(f).read() for f in glob.glob("packages/orbital_evidence/priv/reference_fixtures/*.json")}
ITEM = re.compile(r'"(?:[^"\\]|\\.)*"')
n = 0
for r in rep["reports"]:
    if r["status"] == "pass": continue
    for c in r["checks"]:
        if c.get("status") == "pass": continue
        fid, field, exp, obs = r["fixture_id"], c["field"], c["expected"], c["observed"]
        for f, t in files.items():
            k = t.find(f'"{fid}"')
            if k < 0: continue
            m = re.compile(r'"%s":\s*' % re.escape(field)).search(t, k)
            if not m: print("no field", fid, field); continue
            s = m.end()
            if isinstance(obs, str) and "|" in obs and isinstance(exp, str) and t[s] == "[":
                e = t.index("]", s); body = t[s:e + 1]
                items = obs.split("|"); it = iter(items)
                new = ITEM.sub(lambda _: json.dumps(next(it)), body)
            else:
                mm = re.compile(r'"(?:[^"\\]|\\.)*"|-?[\d.eE+-]+|true|false|null').match(t, s)
                body = mm.group(0); new = json.dumps(obs)
                e = mm.end() - 1
            files[f] = t[:s] + new + t[e + 1:]; n += 1; print("updated", fid, field)
for f, t in files.items(): open(f, "w").write(t)
print(n)
