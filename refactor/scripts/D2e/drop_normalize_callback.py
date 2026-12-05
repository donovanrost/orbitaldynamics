"""D2e: remove the `normalize_operational_feedback` callback; call Feedback.Normalization.normalize/1."""
import re, subprocess
root = "packages/orbital_dynamics/lib"
ALIAS = "  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization\n"
files = subprocess.check_output(["grep", "-rl", "normalize_operational_feedback", root], text=True).split()
for p in files:
    s = open(p).read()
    s = re.sub(r"^\s*normalize_operational_feedback = Keyword\.fetch!\(callbacks, :normalize_operational_feedback\)\n", "", s, flags=re.M)
    s = s.replace("callback!(callbacks, :normalize_operational_feedback).(", "Normalization.normalize(")
    s = s.replace("callbacks.normalize_operational_feedback.(", "Normalization.normalize(")
    s = s.replace("normalize_operational_feedback.(", "Normalization.normalize(")
    # last entry of a keyword list / map: also drop the previous line's comma
    s = re.sub(r",\n\s*normalize_operational_feedback: [^\n]*[^,\n]\n(\s*[\]}])", r"\n\1", s)
    s = re.sub(r"^\s*normalize_operational_feedback: [^\n]*,\n", "", s, flags=re.M)
    if "Normalization." in s and "Feedback.Normalization" not in s and "Feedback.{" not in s:
        s = s.replace("  @moduledoc false\n\n", "  @moduledoc false\n\n" + ALIAS, 1)
    open(p, "w").write(s)
    print(p)
