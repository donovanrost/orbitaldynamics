#!/usr/bin/env python3 -I
"""C5d: transitive file closure (orbital_dynamics lib) of the batch's validator code.
Usage: python3 -I refactor/scripts/C5d/closure.py   (after mix compile in packages/orbital_dynamics)"""
import os, sys, importlib.util
spec = importlib.util.spec_from_file_location("cc", os.path.join(os.path.dirname(__file__), "..", "C4", "contract_closure.py"))
cc = importlib.util.module_from_spec(spec); spec.loader.exec_module(cc)
g = cc.xref_graph()
mod2file, files = cc.module_files()
seeds, reg = cc.artifact_seeds(files, mod2file)
BATCH = ["resource_filter_report.v1","resource_filter_summary.v1","resource_projection_flow_summary.v1",
 "resource_projection_report.v1","resource_summary.v1"]
EXPAND = lambda f: f.endswith(("approval_policy_registry_contracts.ex","model_capability_registry_contracts.ex"))
seen = set(); todo = []
for a in BATCH: todo += list(seeds[a])
while todo:
    f = todo.pop()
    if f in seen: continue
    seen.add(f)
    if f.endswith("_registry_contracts.ex") and not EXPAND(f): continue
    todo += [x for x in g.get(f, ())]
for f in sorted(seen): print(f)
