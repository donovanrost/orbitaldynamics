"""Point `&InputProvenance.build/1` callers at `Families.Summary.input_provenance/1`."""
import re, subprocess, sys
files = subprocess.check_output(
    ["grep", "-rl", "InputProvenance", "packages/orbital_dynamics/lib"], text=True).split()
NEW = "&OrbitalDynamics.CampaignEvidence.Families.Summary.input_provenance/1"
for p in files:
    if "/source_report_summary/input_provenance" in p:
        continue
    s = open(p).read()
    o = s
    s = re.sub(r"^\s*alias OrbitalDynamics\.CandidateRefresh\.SourceReportSummary\.InputProvenance\n", "", s, flags=re.M)
    s = s.replace("&InputProvenance.build/1", NEW)
    s = s.replace("    SourceReportSummary.InputProvenance,\n", "")
    if s != o:
        open(p, "w").write(s)
        print("rewrote", p)
