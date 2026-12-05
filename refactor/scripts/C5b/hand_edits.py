#!/usr/bin/env python3 -I
"""C5b: hand edits on top of the generated specs, found by the equivalence harness (schema bugs:
the exported schema typed a field differently from what the validator and real artifacts carry)."""
import re
L = "packages/orbital_planning/lib/orbital_dynamics/"
def sub(path, old, new):
    t = open(L + path).read()
    if new in t and old not in t: return
    assert old in t, (path, old)
    open(L + path, "w").write(t.replace(old, new, 1))
sub("maneuver_review/report_spec/report_spec.ex", "field :source, :map, required: true", "field :source, :string, required: true")
sub("timeline/preservation_status_spec/preservation_status_spec.ex", "field :protection_category, :map, required: true", "field :protection_category, :string, required: true")
sub("timeline/preservation_status_spec/preservation_status_spec.ex", "field :protection_reason, :map, required: true", "field :protection_reason, :string, required: true")
sub("timeline/activity_state_spec/planned_activity.ex", "field :scenario_id, :stable_id, required: true", "field :scenario_id, :stable_id")
sub("timeline/preservation_status_spec/preservation_status_spec.ex", "field :protection_decision, :map, required: true", "field :protection_decision, :string, required: true")
# The old validator never checks the embedded planned/realized activity rows of a state report;
# the advertised nested required lists are not met by real artifacts. Keep only `id` required.
for f in ("timeline/activity_state_spec/planned_activity.ex", "timeline/activity_state_spec/realized_activity.ex"):
    t = open(L + f).read()
    t = re.sub(r"(  field :(?!id\b)\w+,.*?), required: true", r"\1", t)
    t = re.sub(r"(    field :(?!id\b)\w+,.*?), required: true", r"\1", t)
    open(L + f, "w").write(t)
# The old maneuver_review_report validator checked the JSON safety limits before any traversal.
sub("maneuver_review/report_spec/report_spec.ex", '    version: 1,\n    nested_contracts: ["maneuver_recommendation.v1"]', '    version: 1,\n    json_boundary: true,\n    nested_contracts: ["maneuver_recommendation.v1"]')
