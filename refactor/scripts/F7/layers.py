#!/usr/bin/env python3
"""F7: generate layers.exs for the carved packages (mirrors the deleted orbital_planning layers)."""
import os
PK={"activity":"orbital_activity","governance":"orbital_governance","timeline":"orbital_timeline","link":"orbital_link","resources":"orbital_resources","contacts":"orbital_contacts"}
OPS=["activity","activity_template_catalog","authority_context","communications","contracts","maneuver_review","policy",
"resource_filter","resource_projection","resource_state_trace","resource_summary","subsystem_model","timeline","timeline_feedback"]
HEAD='''# Library layering, bottom to top. A file may depend only on files in its own
# layer or a lower one. A file belongs to the layer with its longest matching
# path prefix under lib/. Within a layer, top-level namespaces must not depend
# on each other in a cycle. Checked by `mix orbital.layers` (part of tools/gate).
[
'''
def stem(p): return p[:-3] if p.endswith(".ex") else p
def fmt(paths, indent="       "):
    return ",\n".join(f'{indent}"{p}"' for p in sorted(paths))
for pkg,name in PK.items():
    base=f"packages/{name}/lib"
    fs=[]
    for d,_,x in os.walk(base):
        for f in x:
            if f.endswith(".ex"): fs.append(stem(os.path.relpath(os.path.join(d,f),base)))
    lay=[]
    ops=set(); specs=set(); frag=set(); cat=set(); tasks=set(); contracts=False
    for f in fs:
        parts=f.split("/")
        if parts[0]=="mix": tasks.add("mix"); continue
        if parts[0]=="orbital":     # contact_direction under orbital/activity
            ops.add("/".join(parts[:3])); continue
        if f.endswith("/artifact_catalog"): cat.add(f); continue
        if parts[1]=="planning": frag.add("orbital_dynamics/planning/artifact_fragments"); continue
        k=next((i for i,c in enumerate(parts) if c.endswith("_spec") and i>=2),None)
        if k is not None: specs.add("/".join(parts[:k+1]))
        if parts[1]=="contracts": contracts=True
        ops.add("orbital_dynamics/"+parts[1])
    out=HEAD
    out+=f'''  # Activities, timelines, communications, policy and resource planning artifacts.
  {{:ops_planning,
   [
     # Moved contract helpers, specs and resource producers reference each other (BUG-R1-1, BUG-C5d-1, DEC-C5c-4).
     namespace_cycles: false,
     paths: [
{fmt(ops,"       ")}
     ]
   ]}},
'''
    if contracts: out+='''  # Hand-written contract validators the bridged specs still call (C5 follow-up: split them).
  {:contracts, [paths: ["orbital_dynamics/contracts"]]},
'''
    if frag: out+='''  # Shared fragments the specs nest.
  {:artifact_fragments, [paths: ["orbital_dynamics/planning/artifact_fragments"]]},
'''
    if specs: out+=f'''  # Artifact specs.
  {{:artifact_specs,
   [
     paths: [
{fmt(specs,"       ")}
     ]
   ]}},
'''
    out+=f'''  # The package catalogue lists every contract module above.
  {{:catalog, [paths: [{", ".join(chr(34)+c+chr(34) for c in sorted(cat))}]]}}'''
    if tasks: out+=''',
  # Policy export mix task.
  {:tasks, [paths: ["mix"]]}'''
    out+="\n]\n"
    open(f"packages/{name}/layers.exs","w").write(out)
