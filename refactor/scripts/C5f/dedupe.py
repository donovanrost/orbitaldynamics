#!/usr/bin/env python3 -I
"""C5f: post-process generated specs: fix the Spec namespace and promote identical fragments
(recursively identical, including the siblings they nest) to one shared module under
OrbitalDynamics.CampaignPlanner.SpecFragments (contracts/campaign_spec_fragments/)."""
import os, re, hashlib, collections
LIB = "packages/orbital_dynamics/lib/orbital_dynamics/contracts"
DIRS = ["branch_comparison_report_spec", "campaign_plan_search_trace_spec", "campaign_repair_spec",
        "campaign_request_lint_spec", "campaign_strategy_spec", "constraint_report_spec",
        "objective_satisfaction_report_spec", "objective_tradeoff_report_spec",
        "optimizer_contract_spec", "quality_gate_report_spec", "score_term_report_spec",
        "strategy_branch_spec"]
SHARED_NS = "OrbitalDynamics.CampaignPlanner.SpecFragments"
SHARED_DIR = LIB + "/campaign_spec_fragments"
txt = {}
for d in DIRS:
    for f in sorted(os.listdir(os.path.join(LIB, d))):
        p = os.path.join(LIB, d, f)
        txt[p] = open(p).read().replace("OrbitalDynamics.Artifact.Spec", "Orbital.Artifact.Spec")
def modname(t): return re.search(r"defmodule (\S+) do", t).group(1)
def is_root(t): return "contract:" in t.split("schema_contract_field")[0] and "fragment: true" not in t.split("\n\n")[1] if "\n\n" in t else False
roots = {p for p, t in txt.items() if re.search(r"use Orbital.Artifact.Spec,\s*\n\s*contract:", t)}
mod2path = {modname(t): p for p, t in txt.items()}
sig = {}
def signature(p):
    if p in sig: return sig[p]
    t = txt[p]; m = modname(t); parent = re.sub(r"\.[A-Z]\w*$", "", m)
    t = t.replace("defmodule " + m + " do", "defmodule MOD do")
    def sub(mm):
        sib = mm.group(1)
        q = mod2path.get(sib)
        return "<%s>" % (signature(q) if q else sib)
    t = re.sub(r"(?:nested\()?(" + re.escape(parent) + r"\.[A-Z]\w*)\)?", lambda mm: "SIB(" + sub(mm) + ")", t)
    sig[p] = hashlib.md5(t.encode()).hexdigest()
    return sig[p]
groups = collections.defaultdict(list)
for p in txt:
    if p in roots: continue
    groups[signature(p)].append(p)
used = set(); rename = {}; canon = {}
for h, ps in sorted(groups.items(), key=lambda kv: sorted(kv[1])[0]):
    if len(ps) < 2: continue
    ps = sorted(ps)
    base = collections.Counter(os.path.basename(p)[:-3] for p in ps).most_common(1)[0][0]
    cam = "".join(w.capitalize() for w in base.split("_"))
    name = cam; i = 2
    while name in used: name = "%s%d" % (cam, i); i += 1
    used.add(name)
    full = SHARED_NS + "." + name
    for p in ps: rename[modname(txt[p])] = full
    canon[full] = ps[0]
print(len([g for g in groups.values() if len(g) > 1]), "shared fragments", sum(len(g) for g in groups.values() if len(g) > 1), "files")
def apply(t):
    for old, new in sorted(rename.items(), key=lambda kv: -len(kv[0])):
        t = re.sub(re.escape(old) + r"(?![\w])", new, t)
    return t
os.makedirs(SHARED_DIR, exist_ok=True)
for full, p in canon.items():
    snake = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", full.split(".")[-1]).lower()
    t = apply(txt[p])  # module name itself already renamed to full
    open(SHARED_DIR + "/" + snake + ".ex", "w").write(t)
shared_paths = set(p for ps in groups.values() if len(ps) > 1 for p in ps)
for p in shared_paths: os.remove(p)
for p, t in txt.items():
    if p in shared_paths: continue
    open(p, "w").write(apply(t))
