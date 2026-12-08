#!/usr/bin/env python3 -I
"""P5k: replace the repeated context and tail fields of the timeline-diff feedback event maps by
TimelineDiffFields.changed_event_context/1, removed_event_context/1 and
PressureSupport.review_feedback_tail/4. usage: convert_timeline_diff_tails.py <file>..."""
import re, sys

TT = r'TimelineDiffFields\.transition_field\(\s*row,\s*"%s"\s*\)'
def kv(key, val):
    return r'\s*"%s" =>\s*%s,\n' % (key, val)

CHANGED = [
    ("source_activity_id", r'row\["source_activity_id"\]'),
    ("replacement_activity_id", r'row\["replacement_activity_id"\]'),
    ("source_activity_ids", r'TimelineDiffFields\.changed_source_activity_ids\(row\)'),
    ("timeline_id", r'row\["timeline_id"\]'),
    ("diff_status", r'row\["diff_status"\]'),
    ("changed_fields", r'row\["changed_fields"\]'),
    ("required_operator_action", r'row\["required_operator_action"\]'),
    ("status_transition", r'TimelineDiffFields\.status_transition\(row\)'),
    ("transition_type", TT % "transition_type"),
    ("transition_category", TT % "transition_category"),
    ("transition_reason", r'TimelineDiffFields\.transition_reason\(row\)'),
    ("requires_operator_review", TT % "requires_operator_review"),
]
REMOVED = [
    ("source_activity_id", r'row\["source_activity_id"\]'),
    ("source_activity_ids", r'TimelineDiffFields\.source_activity_ids\(row\)'),
    ("timeline_id", r'row\["timeline_id"\]'),
    ("diff_status", r'row\["diff_status"\]'),
    ("required_operator_action", r'row\["required_operator_action"\]'),
]

TAIL = re.compile(
    r'(?P<fields>.*?)'
    r'\s*"derivation_reasons" => (?P<reasons>\[[^\]]*\]|[\w.]+\([^\n]*\)),\n'
    r'\s*"feedback_source" => source_path,\n'
    r'\s*"feedback_scope" => "timeline_diff",\n'
    r'(?:\s*"feedback_key" =>\s*(?P<key>(?:(?!"trust_boundary").)*?),\n)?'
    r'\s*"trust_boundary" => TimelineDiffFields\.trust_boundary\(row\)\n',
    re.S)

MAP = re.compile(r'(?P<open>%\{\n)(?P<body>(?:(?!%\{).)*?)(?P<close>\n(?P<ind> *)\})', re.S)

def convert_map(m):
    body = m.group('body') + "\n"
    t = TAIL.fullmatch(body)
    if not t:
        return m.group(0)
    fields = t.group('fields').rstrip() + "\n"
    ctx = None
    for name, spec in (("changed_event_context", CHANGED), ("removed_event_context", REMOVED)):
        new = fields
        ok = True
        for key, val in spec:
            new, n = re.subn(r'\n?' + kv(key, val), "\n", new, count=1)
            if n == 0:
                ok = False
                break
        if ok:
            ctx, fields = name, new
            break
    # fields may keep a trailing comma from the last removed/previous entry
    fields = fields.rstrip().rstrip(',')
    ind = m.group('ind')
    out = m.group('open') + fields + "\n" + ind + "}"
    if ctx:
        out += "\n" + ind + "|> Map.merge(TimelineDiffFields.%s(row))" % ctx
    opts = "reasons: " + t.group('reasons')
    if t.group('key'):
        opts += ", key: " + t.group('key')
    out += "\n" + ind + '|> Map.merge(PressureSupport.review_feedback_tail(row, source_path, "timeline_diff", %s))' % opts
    return out

for path in sys.argv[1:]:
    s = open(path).read()
    s2 = MAP.sub(convert_map, s)
    open(path, "w").write(s2)
    print(path, "changed" if s != s2 else "UNCHANGED")

# Second pass: maps whose tail was not convertible but that still carry the whole changed-activity
# context block (twelve consecutive keys) get TimelineDiffFields.changed_event_context/1.
BLOCK = re.compile(r'\n?' + ''.join(kv(k, v) for k, v in CHANGED))
MAP2 = re.compile(r'(?P<open>%\{\n)(?P<body>(?:(?!%\{).)*?)(?P<close>\n(?P<ind> *)\})', re.S)

def convert_block(m):
    body = m.group('body') + "\n"
    new, n = BLOCK.subn("\n", body, count=1)
    if not n:
        return m.group(0)
    new = new.rstrip().rstrip(',')
    ind = m.group('ind')
    return m.group('open') + new + "\n" + ind + "}\n" + ind + "|> Map.merge(TimelineDiffFields.changed_event_context(row))"

for path in sys.argv[1:]:
    s = open(path).read()
    s2 = MAP2.sub(convert_block, s)
    if s2 != s:
        open(path, "w").write(s2)
        print(path, "context block converted")
