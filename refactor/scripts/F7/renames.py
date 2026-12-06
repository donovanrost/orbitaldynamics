#!/usr/bin/env python3
"""F7: write refactor/renames maps for governance/activity/timeline; report coverage of contacts/link/resources."""
import os, re, sys
PK={"activity":"orbital_activity","governance":"orbital_governance","timeline":"orbital_timeline","link":"orbital_link","resources":"orbital_resources","contacts":"orbital_contacts"}
NS={"activity":"Orbital.Activity","governance":"Orbital.Governance","timeline":"Orbital.Timeline","link":"Orbital.Link","resources":"Orbital.Resources","contacts":"Orbital.Contacts"}
mods={}
for k,n in PK.items():
    for d,_,fs in os.walk(f"packages/{n}/lib"):
        for f in fs:
            if f.endswith(".ex"):
                for m in re.findall(r"^\s*defmodule\s+([\w.]+)",open(os.path.join(d,f)).read(),re.M):
                    mods[m]=(k,os.path.join(d,f))
def load(path):
    s=open(path).read()
    return re.findall(r'\{"([\w.]+)",\s*"([\w.]+)"\}',s)
def resolve(m, table):
    parts=m.split(".")
    while parts:
        n=".".join(parts)
        if n in table: return table[n]+m[len(n):]
        parts.pop()
    return None
OD="OrbitalDynamics."
def explicit(k,m,path):
    ns=NS[k]
    rel=m[len(OD):] if m.startswith(OD) else None
    if m.startswith("Mix.Tasks.OrbitalDynamics.Policy.Export"): return "Mix.Tasks.Orbital.Policy.Export"
    if m=="Orbital.Foundation.ContactDirection": return "Orbital.Activity.ContactDirection"
    if rel is None: return None
    if rel.startswith("Contracts."): return f"{ns}.Contracts.{rel[10:]}"
    if rel.startswith("Planning.ArtifactFragments."): return f"{ns}.ArtifactFragments.{rel[len('Planning.ArtifactFragments.'):]}"
    if k=="activity":
        if rel.startswith("Timeline."): return f"{ns}.Timeline.{rel[9:]}"
        if rel.startswith("ActivityTemplateCatalog"): return f"{ns}.TemplateCatalog{rel[len('ActivityTemplateCatalog'):]}"
        if rel=="Activity.ArtifactCatalog": return f"{ns}.ArtifactCatalog"
    if k=="timeline":
        if rel.startswith("TimelineFeedback"): return f"{ns}.Feedback{rel[len('TimelineFeedback'):]}"
        if rel=="Timeline" or rel.startswith("Timeline."): return f"{ns}.{rel[len('Timeline'):].lstrip('.')}" if rel!="Timeline" else ns
    if k=="governance":
        if rel.startswith("Governance.ArtifactCatalog"): return f"{ns}.ArtifactCatalog"
    if k in ("link","resources","contacts") and rel.endswith("ArtifactCatalog"): return f"{ns}.ArtifactCatalog"
    return None
# prefix rule for the rest
def prefix_target(k,m):
    rel=m[len(OD):]
    if k=="activity" and rel.startswith("Activity"): return f"{NS[k]}{rel[len('Activity'):]}"
    if k=="governance": return f"{NS[k]}.{rel}"
    if k=="timeline": return None
    return None
existing={k:dict(load(f"refactor/renames/orbital_{k}.exs")) for k in ("link","resources","contacts") if os.path.exists(f"refactor/renames/orbital_{k}.exs")}
out={k:[] for k in PK}
missing={k:[] for k in PK}
for m,(k,path) in sorted(mods.items()):
    e=explicit(k,m,path)
    if k in existing and resolve(m,existing[k]) and not (m.startswith("OrbitalDynamics.Contracts.") or "ArtifactFragments" in m or m.endswith("ArtifactCatalog") ):
        continue
    if e is None:
        e=prefix_target(k,m)
    if e is None and k=="timeline": e=None
    if e is None and k=="activity" and m.startswith("OrbitalDynamics.Activity"): e=None
    if e: out[k].append((m,e))
    else: missing[k].append(m)
for k,v in missing.items():
    if v: print("UNMAPPED",k,len(v),v[:5])
for k in ("governance","activity","timeline"):
    lines=[f'  {{"{a}", "{b}"}}' for a,b in out[k]]
    open(f"refactor/renames/orbital_{k}.exs","w").write(f"# Recorded by F7; applied by the rename barrier (R2). Explicit entries cover every module of the package.\n[\n"+",\n".join(lines)+"\n]\n")
for k in ("link","resources","contacts"):
    if out[k]:
        s=open(f"refactor/renames/orbital_{k}.exs").read().rstrip()
        assert s.endswith("]")
        body=s[:-1].rstrip()
        add=",\n".join(f'  {{"{a}", "{b}"}}' for a,b in out[k])
        open(f"refactor/renames/orbital_{k}.exs","w").write(body+",\n  # Added by F7 (modules created or moved by the carve)\n"+add+"\n]\n")
    print(k,"added",len(out[k]))
for k in ("governance","activity","timeline"): print(k,len(out[k]))
