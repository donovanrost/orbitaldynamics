"""Splits accepted_state_evidence_authority.ex into cohesive modules (D3c2).
Run once from the repo root on the pre-split file (git show HEAD~:... if replaying)."""
import re,sys,collections,os,subprocess
sys.path.insert(0,"refactor/scripts/D3c2")
from parse import parse,text,SRC
R="OrbitalDynamics.CandidateRefresh.AcceptedStateEvidence"
FACADE="OrbitalDynamics.CandidateRefresh.AcceptedStateEvidenceAuthority"
O="Orbital.OrbitData"
MODS={ # key -> (full module, path)
 'Facade':(FACADE,SRC),
 'Spec':(R+".ProjectionSpec","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/projection_spec.ex"),
 'CovIssues':(R+".CovarianceIssues","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/covariance_issues.ex"),
 'CovSigs':(R+".CovarianceSignatures","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/covariance_signatures.ex"),
 'TxRec':(R+".TransactionRecords","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/transaction_records.ex"),
 'TxVal':(R+".TransactionValues","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/transaction_values.ex"),
 'TxScan':(R+".TransactionScan","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/transaction_scan.ex"),
 'Handoff':(R+".HandoffSummary","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/handoff_summary.ex"),
 'Preflight':(R+".Preflight","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/preflight.ex"),
 'Support':(R+".Support","packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh/accepted_state_evidence/support.ex"),
 'CovState':(O+".CovarianceStateChecks","packages/orbital_orbit_data/lib/orbital/orbit_data/covariance_state_checks.ex"),
 'CovRules':(O+".CovarianceRules","packages/orbital_orbit_data/lib/orbital/orbit_data/covariance_rules.ex"),
 'EvVals':(O+".EvidenceValues","packages/orbital_orbit_data/lib/orbital/orbit_data/evidence_values.ex"),
 'EvSpec':(O+".EvidenceSpec","packages/orbital_orbit_data/lib/orbital/orbit_data/evidence_spec.ex"),
}
ART={'issue':('Orbital.Artifact.JsonSafety.Issue','new'),'maybe_issue':('Orbital.Artifact.JsonSafety.Issue','maybe'),
 'bounded_integer?':('Orbital.Artifact.JsonSafety.Bounds','integer?'),'bounded_number?':('Orbital.Artifact.JsonSafety.Bounds','number?'),
 'bounded_list_items':('Orbital.Artifact.JsonSafety.Bounds','list_items'),'length_bounded':('Orbital.Artifact.JsonSafety.Bounds','length_of'),
 'key_form':('Orbital.Artifact.JsonSafety.Bounds','key_form'),'maybe_put':('Orbital.Artifact.Encoding','maybe_put'),
 'fetch_known_public_field':('FETCH','fetch_public_field')}
RANGES=[(0,771,'Spec'),(772,846,'Facade'),(847,1377,'CovIssues'),(1378,1843,'CovSigs'),(1844,2588,'TxRec'),(2589,3390,'TxVal'),(3391,3917,'TxScan'),(3918,4409,'Facade'),(4410,4968,'CovState'),(4969,5580,'CovRules'),(5581,6130,'Handoff'),(6131,6899,'Preflight'),(6900,99999,'Support')]
EV_NAMES="field field_present? map_field exact_bounded_text nonempty_exact_text nonempty_binary_text invalid_text_detail normalized_value encoded_value atom_value_token".split()
DROP="deterministic_known_entries fetch_known_public_field fetch_public_field key_matches? bounded_binary".split()  # hand-handled
EVSPEC_ATTRS="max_map_entries max_list_entries max_binary_bytes covariance_fields complete_quality_fields allowed_covariance_statuses component_order supported_ref_frames supported_unit_declarations supported_time_scales covariance_numerical_check_name covariance_numerical_check_claim".split()
def mod_of(line):
    for a,b,m in RANGES:
        if a<=line<=b: return m
gs=parse()
owner={}; groups=collections.defaultdict(list); attrs={}
for g in gs:
    if g['kind']=='attr':
        attrs[g['name']]=g; continue
    n=g['name']
    if n in ART and ART[n][0]!='FETCH' or n in DROP: continue
    m='EvVals' if n in EV_NAMES else mod_of(g['start'])
    if n=='covariance_container_path': m='CovState'
    owner[n]=m; g['mod']=m; groups[m].append(g)
CALL=re.compile(r'(?<![\w.:@])(\w+[?!]?)\(|&(\w+[?!]?)/')
def calls(g):
    t=text(g); return {a or b for a,b in CALL.findall(t)}
owner['fetch_public_field']='EvVals'; owner['bounded_binary']='EvVals'
# closure: orbit-side modules may only call orbit-side/artifact names
ORB={'CovState','CovRules','EvVals'}
changed=True
while changed:
    changed=False
    for g in list(gs):
        if g['kind']=='attr' or g['name'] in DROP or g.get('mod') not in ORB or g['name'] not in owner or owner[g['name']] not in ORB: continue
        for c in calls(g):
            if c in owner and owner[c] not in ORB:
                print("move out of orbit:",g['name'],"calls",c); owner[g['name']]='Support'; g['mod']='Support'; changed=True;break
            if c in ART or c in DROP: continue
    for g in gs:
        if g['kind']=='attr' or g['name'] not in owner or owner[g['name']] in ORB: continue
# anything in ORB calling a name now outside ORB -> out as well (iterate)
changed=True
while changed:
    changed=False
    for g in gs:
        if g['kind']=='attr' or g['name'] in DROP or g['name'] not in owner or owner[g['name']] not in ORB: continue
        for c in calls(g):
            if c in owner and owner[c] not in ORB:
                print("move out (transitive):",g['name'],"calls",c); owner[g['name']]='Support'; g['mod']='Support'; changed=True;break
groups=collections.defaultdict(list)
for g in gs:
    if g['kind']!='attr' and g['name'] in owner and g['name'] not in DROP: g['mod']=owner[g['name']]; groups[g['mod']].append(g)
# exports
exported=collections.defaultdict(set)
for g in gs:
    if g['kind']=='attr' or g['name'] not in owner or 'mod' not in g: continue
    for c in calls(g):
        if c in owner and owner[c]!=g['mod']: exported[owner[c]].add(c)
def qual(name,mkey):
    if name in ART:
        mod,new=ART[name]
        if mod=='FETCH': return 'EvVals',new
        return mod,new
    return mkey,name
attr_owner={a:('EvSpec' if a in EVSPEC_ATTRS else 'Spec') for a in attrs}
def short(m): return m.split('.')[-1]
def render(mkey):
    full,path=MODS[mkey]
    body=[];used_attr=set();used_mods=set()
    local={g['name'] for g in groups[mkey]}
    for g in groups[mkey]:
        t=text(g)
        def rep(m):
            full_s=m.group(0)
            n=m.group(1) or m.group(2)
            if n in local and n not in ART: return full_s
            if n not in owner and n not in ART: return full_s
            tm,newn=qual(n,None) if n in ART else (owner[n],n)
            if tm==mkey: return full_s
            used_mods.add(tm)
            alias=short(MODS[tm][0]) if tm in MODS else short(tm)
            if m.group(1): return f"{alias}.{newn}("
            return f"&{alias}.{newn}/"
        t=CALL.sub(rep,t)
        # FETCH rename inside fetch calls handled by name
        for a in set(re.findall(r'@(\w+)',t)): 
            if a in attrs: used_attr.add(a)
        # export private -> public
        if g['name'] in exported[mkey] and g['kind']=='defp':
            t=re.sub(r'(?m)^(  )defp ',r'\1def ',t)
            t="  @doc false\n"+t
        body.append(t)
    return full,path,body,used_attr,used_mods

EV_HAND = """  @doc false
  def fetch_public_field(map, key), do: PublicFields.fetch(map, key, @max_map_entries)

  @doc false
  def bounded_binary(value) do
    case Bounds.binary(value, @max_binary_bytes) do
      {:ok, value} -> {:ok, value}
      {:error, :oversize} -> {:error, "accepted_state_evidence_binary_oversize"}
      {:error, :invalid_utf8} -> {:error, "accepted_state_evidence_invalid_utf8"}
    end
  end"""
DOCS={
'Facade':"Builds the accepted-state OrbitData evidence-authority summary carried by candidate refresh.\n\n  Public entry points for summarising an accepted planning state, a refresh wrapper or an\n  already-built candidate-refresh handoff. Covariance acceptance rules live in\n  `Orbital.OrbitData.CovarianceRules`; the bounded wrapper scan lives in\n  `AcceptedStateEvidence.TransactionScan`.",
'Spec':"Projection field lists, scan budgets and handoff constants for accepted-state evidence.",
'CovIssues':"Per-field covariance issue accumulation for the single-pass refresh-wrapper transaction.",
'CovSigs':"Covariance signature comparison and quality predicates for the refresh-wrapper transaction.",
'TxRec':"Records covariance and state evidence while the refresh-wrapper transaction walks a value.",
'TxVal':"Known-field and value projection for the refresh-wrapper transaction.",
'TxScan':"Bounded scan, drop and projection traversal for the refresh-wrapper transaction.",
'Handoff':"Validation and normalisation of embedded candidate-refresh handoff summaries.",
'Preflight':"Public-shape preflight scans over accepted-state values and refresh wrappers.",
'Support':"Projection actions, key tokens and bounded entry helpers shared by the evidence scans.",
'CovState':"Per-state covariance acceptance checks for accepted planning state spacecraft states.",
'CovRules':"Covariance support predicates, signatures and conflict rules for accepted OrbitData evidence.",
'EvVals':"Bounded text, token and field access helpers over untrusted accepted-state evidence.",
'EvSpec':"Limits and covariance vocabulary for accepted OrbitData evidence.",
}
def emit(mkey,fullname,path,header_aliases,attr_lines,body,spec_exports=None):
    out=[f"defmodule {fullname} do",f'  @moduledoc """\n  {DOCS[mkey]}\n  """',""]
    if header_aliases: out+=[f"  alias {a}" for a in sorted(header_aliases)]+[""]
    if attr_lines: out+=attr_lines+[""]
    out+="\n\n".join(body).split("\n") if body else []
    if spec_exports: out+=[""]+spec_exports
    out+=["end",""]
    os.makedirs(os.path.dirname(path),exist_ok=True)
    open(path,"w").write("\n".join(out))
for mkey in MODS:
    if mkey in ('Spec','EvSpec'):
        names=[a for a in attrs if attr_owner[a]==mkey]
        full,path=MODS[mkey]
        lines=[];al=set();hdr=[]
        used=set()
        for a in names:
            t="\n".join(attrs[a]['items'][0].get('pre',[])+attrs[a]['items'][0]['lines'])
            used|={x for x in re.findall(r'@(\w+)',t) if x in attrs and x!=a}
            lines.append(t.rstrip())
        if mkey=='Spec':
            for a in sorted(x for x in used if attr_owner[x]!=mkey):
                al.add(MODS['EvSpec'][0]); hdr.append(f"  @{a} {short(MODS['EvSpec'][0])}.{a}()")
        text_attrs="\n\n".join(lines)
        text_attrs=re.sub(r"  @encoding_projection_atom_by_key.*?\n  end\)\n",'',text_attrs,flags=re.S)
        exports=[f"  def {a}, do: @{a}" for a in names]
        emit(mkey,full,path,al,hdr,[text_attrs] if False else [],None)
        # write manually
        out=[f"defmodule {full} do",f'  @moduledoc """\n  {DOCS[mkey]}\n  """',""]
        out+=[f"  alias {a}" for a in sorted(al)]+([""] if al else [])
        out+=hdr+([""] if hdr else [])
        out.append(text_attrs); out.append("")
        out+=exports; out+=["end",""]
        open(path,"w").write("\n".join(out)); continue
    full,path,body,used_attr,used_mods=render(mkey)
    if mkey=='EvVals': used_attr|={'max_map_entries','max_binary_bytes'}
    al=set();hdr=[]
    for tm in used_mods:
        al.add(MODS[tm][0] if tm in MODS else tm)
    for a in sorted(used_attr):
        sm=attr_owner[a]; al.add(MODS[sm][0]); hdr.append(f"  @{a} {short(MODS[sm][0])}.{a}()")
    if mkey=='Facade':
        # keep: rewrite in place
        pass
    if mkey=='EvVals':
        body.insert(0,EV_HAND); al.add('Orbital.Artifact.JsonSafety.PublicFields'); al.add('Orbital.Artifact.JsonSafety.Bounds')
    emit(mkey,full,path,al,hdr,body)
print({k:sum(len(text(g).split("\n")) for g in v) for k,v in groups.items()})
