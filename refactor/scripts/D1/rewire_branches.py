"""D1: point the callers of the old CampaignPlanner pressure-branch modules of link_capacity and
contact_allocation at CampaignEvidence.Families.*.Branches. Run from the repo root."""
import re, subprocess, os
ROOT="packages/orbital_dynamics"
F="OrbitalDynamics.CampaignEvidence.Families"
MAP={
 "LinkCapacityPressureBranches":("LinkCapacityBranches",F+".LinkCapacity.Branches"),
 "ContactAllocationPressureBranches":("ContactAllocationBranches",F+".ContactAllocation.Branches"),
 "ContactAllocationReportPressureBranches":("ContactAllocationBranches",F+".ContactAllocation.Branches"),
 "ContactAllocationSummaryPressureBranches":("ContactAllocationBranches",F+".ContactAllocation.Branches"),
}
files=subprocess.check_output(["git","ls-files",ROOT,"--","*.ex","*.exs"],text=True).split()
for p in files:
    if not os.path.exists(p) or "/campaign_evidence/" in p: continue
    t=open(p).read(); o=t
    if not any(k in t for k in MAP): continue
    needed=set()
    t=t.replace("ContactAllocationReportPressureBranches.build(","ContactAllocationBranches.from_reports(")
    t=t.replace("ContactAllocationSummaryPressureBranches.build(","ContactAllocationBranches.from_summaries(")
    for old,(short,full) in MAP.items():
        if re.search(r"\b"+old+r"\b",t):
            needed.add((short,full))
            # drop from multi-alias groups (line with just the token)
            t=re.sub(r"\n[ \t]+"+old+r",?(?=\n)","",t)
            t=re.sub(r"\balias [A-Za-z.]+\.%s\n"%old,"",t)
            t=re.sub(r"\b%s\b"%old,short,t)
    t=re.sub(r"(\{[^{}]*?),\s*\}",r"\1}",t)  # trailing comma before }
    lines="".join("  alias %s, as: %s\n"%(full,short) for short,full in sorted(needed))
    t=t.replace("  @moduledoc false\n","  @moduledoc false\n\n"+lines,1)
    open(p,"w").write(t); print("rewired",p)
