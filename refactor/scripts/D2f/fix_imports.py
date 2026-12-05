"""D2f: recompute the RowSupport import list of every operator review module from its usage."""
import glob, re
ARITY = {"encode_value": 1, "stringify_keys": 1, "review_id": 1, "compact_map": 1, "non_empty_map": 1,
         "first_map": 1, "provider_result_artifact_value": 1, "build_package": 4,
         "matched_policy_escalation": 1, "policy_bound": 1}
for f in glob.glob("packages/orbital_dynamics/lib/orbital_dynamics/operator_review/*.ex"):
    s = open(f).read()
    if not re.search(r"RowSupport,\s+only:", s):
        continue
    body = re.sub(r"  import OrbitalDynamics.OperatorReview.RowSupport,\s+only: \[[^\]]*\]\n\n", "", s)
    names = []
    for n, a in sorted(ARITY.items()):
        defined = re.search(r"^  defp? %s\b" % re.escape(n), body, re.M)
        if not defined and re.search(r"(?<![\w.])%s[(/]" % re.escape(n), body):
            names.append("%s: %d" % (n, a))
    imp = "  import OrbitalDynamics.OperatorReview.RowSupport, only: [%s]\n\n" % ", ".join(names) if names else ""
    s = re.sub(r"  import OrbitalDynamics.OperatorReview.RowSupport,\s+only: \[[^\]]*\]\n\n", imp, s)
    open(f, "w").write(s)
