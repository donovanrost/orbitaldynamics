"""D2e: point every CampaignPlanner.OperationalFeedbackNormalization reference at
CampaignEvidence.Feedback.Normalization (alias rewrite only; callback arities are fixed by hand)."""
import re, subprocess, sys
root = "packages/orbital_dynamics"
files = subprocess.check_output(
    ["grep", "-rl", "OperationalFeedbackNormalization", f"{root}/lib", f"{root}/test"], text=True).split()
NEW = "alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization\n"
for p in files:
    if p.endswith("campaign_planner/operational_feedback_normalization.ex"):
        continue
    s = open(p).read()
    # single alias line
    s = re.sub(r"^(\s*)alias OrbitalDynamics\.CampaignPlanner\.OperationalFeedbackNormalization\n",
               lambda m: m.group(1) + NEW, s, flags=re.M)
    # grouped alias entry
    if "OperationalFeedbackNormalization" in s and re.search(r"alias OrbitalDynamics\.CampaignPlanner\.\{", s):
        def fix(m):
            body = m.group(2)
            body = re.sub(r"\s*OperationalFeedbackNormalization,?", "", body)
            body = re.sub(r",\s*$", "", body.rstrip()) if body.strip() else body
            return m.group(1) + "alias OrbitalDynamics.CampaignPlanner.{" + body + "\n  }\n" + m.group(1) + NEW
        s = re.sub(r"^(\s*)alias OrbitalDynamics\.CampaignPlanner\.\{(.*?)\n\s*\}\n",
                   lambda m: fix(m) if "OperationalFeedbackNormalization" in m.group(2) else m.group(0),
                   s, count=1, flags=re.M | re.S)
    s = s.replace("OperationalFeedbackNormalization", "Normalization")
    open(p, "w").write(s)
    print("rewired", p)
