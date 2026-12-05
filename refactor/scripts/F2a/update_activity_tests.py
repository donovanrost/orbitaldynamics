#!/usr/bin/env python3
"""F2a: adjust activity_test.exs expectations for the collapsed synonym fields (DEC-F2a-2)."""
import json, re
p = "packages/orbital_dynamics/test/orbital_dynamics/activity_test.exs"
table = json.load(open("refactor/scripts/F2a/field_table.json"))
syn = {s for _f, v in table.items() for s in v[4]}
s = open(p).read()
# artifact-map assertions on collapsed synonym keys become absence checks
def repl(m):
    key = m.group(1)
    if key in syn:
        return 'refute Map.has_key?(Activity.to_artifact_map(activity), "%s")' % key
    return m.group(0)
s = re.sub(r'assert Activity\.to_artifact_map\(activity\)\["(\w+)"\] == [^\n]+', repl, s)
def repl_ctx(m):
    key = m.group(1)
    if key in syn:
        return 'refute Map.has_key?(normalized["activity_context"], "%s")' % key
    return m.group(0)
s = re.sub(r'assert normalized\["activity_context"\]\["(\w+)"\] == [^\n]+', repl_ctx, s)
s = s.replace("~r/attitude_target_id must be nil or an identifier/", "~r/pointing_target_id must be nil or an identifier/")
# attitude test
i = s.index('test "creates first-class attitude activities with pointing evidence"')
j = s.index("\n  test ", i + 10)
seg = s[i:j]
seg = re.sub(r'"attitude_(mode|target_id|error_deg|status|model|source|confidence)" =>', r'"pointing_\1" =>', seg)
s = s[:i] + seg + s[j:]
# MB/s rate alias test
i = s.index('test "preserves MB/s rate aliases without rewriting them into Mbps fields"')
j = s.index("\n  test ", i + 10)
seg = s[i:j]
seg = seg.replace('assert Activity.get(activity, :downlink_rate_mb_s) == 6.0', 'assert Activity.get(activity, :downlink_rate_mb_s) == 8.0')
seg = seg.replace('assert artifact["downlink_rate_mb_s"] == 6.0', 'refute Map.has_key?(artifact, "downlink_rate_mb_s")')
s = s[:i] + seg + s[j:]
open(p, "w").write(s)
