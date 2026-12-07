#!/usr/bin/env python3 -I
"""P5f: remove `callbacks` keyword injection from the activity facet/precondition context modules.
Wrapper defps `apply(Keyword.fetch!(callbacks, :k), [..])` become direct delegations to the helper
modules; the `callbacks` parameter is dropped from every signature and call site."""
import re, sys
N = "Orbital.Activity.Timeline.Normalize."
TARGET = {
 "first_boolean": N+"BooleanPolicy.first_boolean",
 "first_value": N+"FieldValuePolicy.first_value",
 "first_number": N+"FieldValuePolicy.first_number",
 "first_scalar_string": N+"FieldValuePolicy.first_scalar_string",
 "encode_value": "Orbital.Artifact.Encoding.encode_scalar",
 "normalized_token": "Orbital.Activity.Timeline.CandidateRejectionVocabulary.normalized_token",
 "activity_template_provenance": N+"TemplateProvenancePolicy.activity_template_provenance",
 "stringify_keys": "Orbital.Artifact.Encoding.stringify_keys",
 "compact_map": "Orbital.Artifact.Encoding.compact_map",
 "numeric_value": "Orbital.Artifact.Encoding.numeric_value",
 "normalize_id_list": N+"ReferenceIdPolicy.normalize_stable",
 "stable_id_value": N+"ReferenceIdPolicy.stable_id_value_of",
 "delta": N+"MetricCalculationPolicy.delta",
 "completion_fraction": N+"MetricCalculationPolicy.completion_fraction",
 "numeric_triplet": N+"NumericValuePolicy.numeric_triplet",
 "vector_norm": N+"NumericValuePolicy.vector_norm",
 "activity_id": N+"IdentityPolicy.activity_id",
}
for f in sys.argv[1:]:
    s = open(f).read()
    # wrappers
    def wrap(m):
        name, args, key, call = m.group(1), m.group(2), m.group(3), m.group(4)
        return "  defp %s(%s),\n    do: %s(%s)" % (name, args, TARGET[key], call.strip("[]"))
    s = re.sub(r"  defp (\w+)\(([^)]*?), callbacks\),\n    do: apply\(Keyword\.fetch!\(callbacks, :(\w+)\), (\[[^\]]*\])\)", wrap, s)
    s = s.replace("(activity, callbacks) when is_list(callbacks)", "(activity)")
    s = re.sub(r"\(unit_interval_aliases\)", "", s)
    # drop the parameter / argument everywhere
    s = re.sub(r",\s*_?callbacks\b(?=\s*\))", "", s)           # trailing arg
    s = re.sub(r"\(\s*_?callbacks\s*\)", "()", s)                # sole arg
    s = re.sub(r",\n\s*_?callbacks\n(\s*\))", r"\n\1", s)
    s = re.sub(r"\n\s*_?callbacks\n(\s*\))", r"\n\1", s)
    s = re.sub(r"\(\s*callbacks\s*,\s*", "(", s)
    open(f, "w").write(s)
    left = [l for l in s.split("\n") if "callbacks" in l]
    print(f, "remaining:", len(left)); [print("   ", l) for l in left[:10]]
