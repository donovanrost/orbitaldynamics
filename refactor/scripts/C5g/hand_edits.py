#!/usr/bin/env python3 -I
"""C5g: hand edits on top of the generated specs, found by the equivalence harness (schema bugs:
the exported schema typed a field differently from what the validator and real artifacts carry)."""
L = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/"
def sub(path, old, new):
    t = open(L + path).read()
    if new in t and old not in t: return
    assert old in t, (path, old)
    open(L + path, "w").write(t.replace(old, new))
# feedback_trust_boundaries is {metric => {key => [source]}} in real artifacts (schema said {metric => [source]})
sub("timeline_feedback_report_spec/report_spec.ex",
    "field :feedback_trust_boundaries, map_of(list_of(:string))",
    "field :feedback_trust_boundaries, map_of(map_of(list_of(:string)))")
# operational_readiness_report.assumptions is a list of strings (the exported schema said object)
sub("operational_readiness_report_spec/report_spec.ex",
    "field :assumptions, :map, required: true",
    "field :assumptions, list_of(:string), required: true")
