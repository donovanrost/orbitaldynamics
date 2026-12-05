"""Splits candidate_refresh/execution_policy.ex into cohesive modules (D3c2)."""
import re,sys,collections,os
sys.path.insert(0,"refactor/scripts/D3c2")
import parse as P
SRC="packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/execution_policy.ex"
BASE="packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/execution_policy/"
R="OrbitalDynamics.CandidateRefresh.ExecutionPolicy"
MODS={'Facade':(R,SRC),'Spec':(R+".Spec",BASE+"spec.ex"),'Identity':(R+".Identity",BASE+"identity.ex"),
 'Document':(R+".Document",BASE+"document.ex"),'Inputs':(R+".Inputs",BASE+"inputs.ex"),
 'Executables':(R+".Executables",BASE+"executables.ex"),'JsonTerms':(R+".JsonTerms",BASE+"json_terms.ex")}
DOCS={'Facade':None,'Spec':"Fixed bundle constants, capabilities, allowlists and limits for the executable candidate-refresh policy.",
'Identity':"Refresh identity and execution-identity alias validation for execution policies.",
'Document':"Policy document construction and capture-time assertions.",
'Inputs':"Normalisation of spacecraft, station, initial-state, coverage and horizon inputs.",
'Executables':"Executable module allowlist, beam digests and candidate source-window bindings.",
'JsonTerms':"Bounded, lossless JSON-shaped term normalisation and canonical encoding for policy inputs."}
RANGES=[(0,447,'Facade'),(448,609,'Identity'),(610,861,'Document'),(862,948,'Identity'),
 (949,1229,'Inputs'),(1230,1300,'Identity'),(1301,1432,'Inputs'),(1433,1498,'Identity'),(1499,1575,'Executables'),(1576,99999,'JsonTerms')]
def mod_of(l):
    for a,b,m in RANGES:
        if a<=l<=b: return m
gs=P.parse(SRC,attach=('doc','spec','impl'))
lines=__import__('subprocess').check_output(["git","show","HEAD:"+SRC]).decode().split("\n")
header="\n".join(lines[:60])
# aliases
al=[]
for m in re.finditer(r"  alias ([\w.]+?)(?:\.\{([^}]*)\})?\n",header):
    if m.group(2) is not None:
        for n in m.group(2).replace("\n"," ").split(","):
            n=n.strip()
            if n: al.append((m.group(1)+"."+n,n.split(".")[-1]))
    else: al.append((m.group(1),m.group(1).split(".")[-1]))
attrs={g['name']:g for g in gs if g['kind']=='attr' and g['name'] not in ('moduledoc','type','enforce_keys','typedoc')}
owner={};groups=collections.defaultdict(list)
for g in gs:
    if g['kind'] in('def','defp'):
        m=mod_of(g['def_start']); owner[g['name']]=m; g['mod']=m; groups[m].append(g)
CALL=re.compile(r'(?<![\w.:@])(\w+[?!]?)\(|&(\w+[?!]?)/')
exported=collections.defaultdict(set)
for g in gs:
    if g['kind'] not in('def','defp'): continue
    for a,b in CALL.findall(P.text(g)):
        c=a or b
        if c in owner and owner[c]!=g['mod']: exported[owner[c]].add(c)
def short(m): return m.split(".")[-1]
def need_aliases(t): return sorted({f for f,s in al if re.search(r'(?<![\w.])'+s+r'\b',t)})
def render(mk):
    full,path=MODS[mk]; used_mods=set(); used_attrs=set(); body=[]
    local={g['name'] for g in groups[mk]}
    for g in groups[mk]:
        t=P.text(g)
        def rep(m):
            n=m.group(1) or m.group(2)
            if n in local or n not in owner or owner[n]==mk: return m.group(0)
            used_mods.add(owner[n]); a=short(MODS[owner[n]][0])
            return f"{a}.{n}(" if m.group(1) else f"&{a}.{n}/"
        t=CALL.sub(rep,t)
        used_attrs|={x for x in re.findall(r'@(\w+)',t) if x in attrs}
        if g['name'] in exported[mk] and g['kind']=='defp':
            t=re.sub(r'(?m)^  defp ','  def ',t)
            if '@doc' not in t.split("def ")[0]: t="  @doc false\n"+t
        body.append(t)
    return body,used_mods,used_attrs
def write(mk,body,used_mods,used_attrs,extra_head=(),tail=()):
    full,path=MODS[mk]
    txt="\n".join(body)
    als=set(need_aliases(txt)); als|={MODS[m][0] for m in used_mods}
    if used_attrs: als.add(MODS['Spec'][0])
    out=[f"defmodule {full} do"]
    out.append('  @moduledoc """\n  '+DOCS[mk]+'\n  """' if DOCS[mk] else None)
    out=[x for x in out if x]
    out.append("")
    out+=[f"  alias {a}" for a in sorted(als)]+([""] if als else [])
    out+=[f"  @{a} {short(MODS['Spec'][0])}.{a}()" for a in sorted(used_attrs)]+([""] if used_attrs else [])
    out+=list(extra_head)
    out.append("\n\n".join(body)); out+=list(tail); out+=["end",""]
    os.makedirs(os.path.dirname(path),exist_ok=True)
    open(path,"w").write("\n".join(out))
# Spec
sp=[];
for n,g in attrs.items():
    sp.append("\n".join(g['items'][0].get('pre',[])+g['items'][0]['lines']).rstrip())
spec_txt="\n\n".join(sp)
als=need_aliases(spec_txt)
out=[f"defmodule {MODS['Spec'][0]} do",'  @moduledoc """\n  '+DOCS['Spec']+'\n  """',""]+[f"  alias {a}" for a in als]+[""]+[spec_txt,""]+[f"  @doc false\n  def {n}, do: @{n}" for n in attrs]+["end",""]
os.makedirs(os.path.dirname(MODS['Spec'][1]),exist_ok=True); open(MODS['Spec'][1],"w").write("\n".join(out))
for mk in MODS:
    if mk in ('Spec','Facade'): continue
    b,um,ua=render(mk); write(mk,b,um,ua)
# facade: header keeps moduledoc, struct, type
b,um,ua=render('Facade')
mod_doc=re.search(r'  @moduledoc """.*?"""\n',header,re.S).group(0)
head=[mod_doc,"",]
txt="\n".join(b)
als=set(need_aliases(txt)); als|={MODS[m][0] for m in um}; als.add(MODS['Identity'][0])
if ua: als.add(MODS['Spec'][0])
head+= [f"  alias {a}" for a in sorted(als)]+[""]
head+=[f"  @{a} {short(MODS['Spec'][0])}.{a}()" for a in sorted(ua)]+[""]
head+=["  @enforce_keys [:document]","  defstruct [:document]","","  @type t :: %__MODULE__{document: map()}",""]
DEL="""
  defdelegate validate_refresh_execution_identity_surfaces(value), to: Identity
  defdelegate validate_refresh_execution_identity_surfaces(value, path), to: Identity
  defdelegate validate_refresh_identity_aliases(refresh, initial_state, coverage), to: Identity
"""
b.append(DEL)
open(SRC,"w").write("defmodule "+R+" do\n"+"\n".join(head)+"\n"+"\n\n".join(b)+"\nend\n")
print({k:sum(len(P.text(g).split("\n")) for g in v) for k,v in groups.items()})
