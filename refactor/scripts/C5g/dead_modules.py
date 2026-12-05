#!/usr/bin/env python3 -I
"""C5g: delete schema-side modules (name matches the C5g families) that no code references any more.
Iterates to a fixpoint. Prints each deleted file."""
import re, os, subprocess, sys
PK = "packages/orbital_dynamics/lib/orbital_dynamics/schema/"
WHITE = re.compile(r"operational|cadence_import|operator_review|timeline_feedback|execution_report|strategy_recommendation|quality_gate|result_artifact_property|readiness")
EXCLUDE = re.compile(r"quality_gate_report|operational_readiness_capability|operational_readiness_gate_json|operational_readiness_evidence")
def all_src():
    out = []
    for root in ("packages",):
        for dp, dn, fs in os.walk(root):
            if "/_build" in dp or "/deps" in dp: continue
            for f in fs:
                if f.endswith((".ex", ".exs")): out.append(os.path.join(dp, f))
    return out
dry = "--dry" in sys.argv
deleted = []
while True:
    srcs = {p: open(p).read() for p in all_src() if p not in deleted}
    changed = False
    for f in sorted(os.listdir(PK)):
        p = PK + f
        if p in deleted or not f.endswith(".ex") or not WHITE.search(f) or EXCLUDE.search(f): continue
        t = srcs.get(p)
        if t is None: continue
        m = re.search(r"defmodule (\S+) do", t)
        mod = m.group(1)
        short = mod.split(".")[-1]
        pat = re.compile(r"\b" + re.escape(mod) + r"\b|\b" + re.escape(short) + r"\b")
        refs = [q for q, tx in srcs.items() if q != p and pat.search(tx)]
        if not refs:
            deleted.append(p); changed = True
            print("dead:", f)
    if not changed: break
if not dry:
    for p in deleted: os.remove(p)
