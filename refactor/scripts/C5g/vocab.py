#!/usr/bin/env python3 -I
"""C5b: replace literal vocabularies / model limits in the generated specs by producer sources
(SPEC_GUIDE step 3). Input: /private/tmp/claude-501/vocab.json from dump_vocab.exs."""
import json, os, re, sys
LIB = "packages/orbital_dynamics/lib/orbital_dynamics/contracts"
MINE = [l.split("\t")[0] + "_spec" for l in open("refactor/scripts/C5g/specs.tsv")] + ["operational_fragments"]
V = json.load(open(sys.argv[1]))
vocab = [(tuple(v["values"]), v["src"]) for v in V["vocab"]]
limits = {tuple(v["values"]): v["src"] for v in V["limits"]}
LIMIT_MSG = {
    "cadence_import_manifest_model_limits": "must match Cadence import manifest model limits",
    "operator_review_package_model_limits": "must match operator review package model limits",
    "operational_readiness_model_limits": "must match operational readiness model limits",
    "operational_readiness_gate_summary_model_limits": "must match operational readiness gate summary model limits",
    "operational_execution_boundary_summary_model_limits": "must match operational execution boundary summary model limits",
    "operational_import_eligibility_summary_model_limits": "must match operational import eligibility summary model limits",
    "quality_gate_summary_model_limits": "must match quality gate summary model limits",
    "quality_gate_unavailable_resource_summary_model_limits": "must match quality gate unavailable-resource summary model limits",
    "quality_gate_operator_training_summary_model_limits": "must match quality gate operator-training summary model limits",
    "quality_gate_schema_validation_summary_model_limits": "must match quality gate schema-validation summary model limits",
    "quality_gate_import_readiness_summary_model_limits": "must match quality gate import-readiness summary model limits",
    "timeline_feedback_report_model_limits": "must match timeline feedback report model limits",
    "timeline_report_model_limits": "must match timeline report model limits",
}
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
    if os.path.basename(dp) in MINE:
        files += [os.path.join(dp, f) for f in fs if f.endswith(".ex")]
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
    t2 = re.sub(r"field :model_limits,[^\n]*const: \[[^\]]*\]\n\n?", lim, t)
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
