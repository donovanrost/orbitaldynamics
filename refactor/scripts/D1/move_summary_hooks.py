"""D1: move the contact_allocation / link_capacity source-report-summary modules into
CampaignEvidence.Families (hook modules of the summary stage). Replayable: run from the repo root."""
import os, re, subprocess, sys

ROOT = "packages/orbital_dynamics"
OLD = f"{ROOT}/lib/orbital_dynamics/candidate_refresh/source_report_summary"
NEW = f"{ROOT}/lib/orbital_dynamics/campaign_evidence/families"
MODS = {
    "OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactAllocation":
        "OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Summary",
    "OrbitalDynamics.CandidateRefresh.SourceReportSummary.LinkCapacity":
        "OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Summary",
}
MOVES = [
    (f"{OLD}/contact_allocation.ex", f"{NEW}/contact_allocation/summary.ex"),
    (f"{OLD}/contact_allocation", f"{NEW}/contact_allocation/summary"),
    (f"{OLD}/link_capacity.ex", f"{NEW}/link_capacity/summary.ex"),
    (f"{OLD}/link_capacity", f"{NEW}/link_capacity/summary"),
]
for src, dst in MOVES:
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    subprocess.check_call(["git", "mv", src, dst])

files = subprocess.check_output(
    ["git", "ls-files", ROOT, "--", "*.ex", "*.exs"], text=True).split()
for path in files:
    if not os.path.exists(path):
        continue
    text = open(path).read()
    new = text
    for old, repl in MODS.items():
        new = re.sub(re.escape(old) + r"(?![A-Za-z0-9_])", repl, new)
    if new != text:
        open(path, "w").write(new)
        print("rewrote", path)
