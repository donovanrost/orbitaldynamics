#!/usr/bin/env python3 -I
"""C5b: replace literal vocabularies / model limits in the generated specs by producer sources
(SPEC_GUIDE step 3). Input: /private/tmp/claude-501/vocab.json from dump_vocab.exs."""
import json, os, re, sys
LIB = "packages/orbital_planning/lib/orbital_dynamics"
V = json.load(open(sys.argv[1]))
vocab = [(tuple(v["values"]), v["src"]) for v in V["vocab"]]
limits = {tuple(v["values"]): v["src"] for v in V["limits"]}
LIMIT_MSG = {"timeline_report_model_limits": "must match timeline report model limits",
             "timeline_feedback_report_model_limits": "must match timeline activity state model limits",
             "policy_model_limits": "must match policy model limits",
             "maneuver_recommendation_model_limits": "must match maneuver recommendation model limits",
             "maneuver_review_report_model_limits": "must match maneuver review report model limits"}
def src(s): return "{%s, :%s, [], :%s}" % (s[0], s[1], s[3])
def lookup(lit):
    for vals, s in vocab:
        if vals == lit: return s
    return None
LIST = re.compile(r"\[\s*((?:\"[^\"]*\"\s*,?\s*)+)\]")
def lits(body): return tuple(re.findall(r'"([^"]*)"', body))
stats = {"enum": 0, "keys": 0, "limits": 0}
files = []
for dp, _, fs in os.walk(LIB):
    if dp.endswith("_spec") or dp.endswith("artifact_fragments"):
        files += [os.path.join(dp, f) for f in fs]
for p in files:
    t = open(p).read()
    # model_limits blocks
    def lim(m):
        block = m.group(0)
        values = tuple(re.findall(r'"([^"]*)"', block.split("const:", 1)[1]))
        s = limits.get(values)
        if s is None:
            print("UNMATCHED limits", p, values); return block
        stats["limits"] += 1
        msrc = "{%s, :%s, []}" % (s[0], s[1])
        req = "required: true,\n    " if "required: true" in block else ""
        return "field :model_limits, list_of(enum(%s)),\n    %sconst: {:source, %s},\n    const_message: \"%s\"\n\n" % (msrc, req, msrc, LIMIT_MSG[s[1]])
    t2 = re.sub(r"field :model_limits,.*?const: \[[^\]]*\]\n\n?", lim, t, flags=re.S)
    used = {}
    if t2 != t:
        # the attribute (same source for the file): re-derive from the first limit match
        pass
    def en(m):
        v = lits(m.group(1))
        if len(v) < 3: return m.group(0)
        s = lookup(v)
        if not s: return m.group(0)
        stats["enum"] += 1
        return "enum(%s)" % src(s)
    t3 = re.sub(r"enum\(\s*\[\s*((?:\"[^\"]*\"\s*,?\s*)+)\]\s*\)", en, t2)
    def keys(m):
        v = lits(m.group(1))
        if len(v) < 3: return m.group(0)
        s = lookup(v)
        if not s: return m.group(0)
        stats["keys"] += 1
        return "keys: %s" % src(s)
    t4 = re.sub(r"keys: \[\s*((?:\"[^\"]*\"\s*,?\s*)+)\]", keys, t3)
    if t4 != t:
        open(p, "w").write(t4)
print(stats)
