"""Point summary registry entries at their declaration modules: register_summaries.py family..."""
import re, sys
P = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families/summary.ex"
s = open(P).read()
for fam in sys.argv[1:]:
    camel = "".join(w.capitalize() for w in fam.split("_"))
    mod = f"OrbitalDynamics.CampaignEvidence.Families.{camel}.Summary"
    pat = re.compile(r"(    " + fam + r":\s*\{\"[a-z_]+\", :(?:plain|deduplicated),\s*)&Legacy\.[A-Za-z_.]+/1\}")
    s, n = pat.subn(lambda m: m.group(1) + mod + "}", s)
    assert n == 1, fam
open(P, "w").write(s)
