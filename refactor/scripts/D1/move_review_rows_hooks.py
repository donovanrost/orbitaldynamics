"""D1: move the OperatorReview link_capacity / contact_allocation row builders into
CampaignEvidence.Families (hook modules of the review_rows stage). Run from the repo root."""
import os, re, subprocess
ROOT = "packages/orbital_dynamics"
OLD = f"{ROOT}/lib/orbital_dynamics/operator_review"
NEW = f"{ROOT}/lib/orbital_dynamics/campaign_evidence/families"
P = "OrbitalDynamics."
MODS = {
    P + "OperatorReview.ContactAllocationSummary": P + "CampaignEvidence.Families.ContactAllocation.SummaryReviewRows",
    P + "OperatorReview.ContactAllocation": P + "CampaignEvidence.Families.ContactAllocation.ReviewRows",
    P + "OperatorReview.LinkCapacity": P + "CampaignEvidence.Families.LinkCapacity.ReviewRows",
}
for src, dst in [
    (f"{OLD}/contact_allocation_summary.ex", f"{NEW}/contact_allocation/summary_review_rows.ex"),
    (f"{OLD}/contact_allocation.ex", f"{NEW}/contact_allocation/review_rows.ex"),
    (f"{OLD}/link_capacity.ex", f"{NEW}/link_capacity/review_rows.ex"),
]:
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    subprocess.check_call(["git", "mv", src, dst])
files = subprocess.check_output(["git", "ls-files", ROOT, "--", "*.ex", "*.exs"], text=True).split()
for path in files:
    if not os.path.exists(path):
        continue
    text = open(path).read()
    new = text
    for old, repl in MODS.items():
        new = re.sub(re.escape(old) + r"(?![A-Za-z0-9_])", repl, new)
    if new != text:
        open(path, "w").write(new)
