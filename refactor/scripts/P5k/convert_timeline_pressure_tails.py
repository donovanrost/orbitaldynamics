#!/usr/bin/env python3 -I
"""P5k: replace the feedback_source/scope/key/trust_boundary/derivation_reasons run of the
timeline pressure events by PressureSupport.review_feedback_tail/4. usage: <file>"""
import re, sys
TAIL = re.compile(
    r'\n[ ]+"feedback_source" => source_path,\n'
    r'[ ]+"feedback_scope" => (?P<scope>"[a-z_]+"),\n'
    r'[ ]+"feedback_key" => (?P<key>[^\n]*),\n'
    r'[ ]+"trust_boundary" => operator_review_trust_boundary\((?P<src>\w+)\),\n'
    r'[ ]+"derivation_reasons" => (?P<reasons>\[[^\]]*\])(?P<comma>,?)')
path = sys.argv[1]
s = open(path).read()
out, pos = [], 0
while True:
    m = TAIL.search(s, pos)
    if not m:
        out.append(s[pos:]); break
    out.append(s[pos:m.start()])
    # the map ends at the next closing brace line at the same indent as the map opener
    indent = re.search(r'\n([ ]+)\n?', s[m.start():]).group(1) if False else None
    rest = s[m.end():]
    close = re.search(r'\n( +)\}\n', rest)
    call = ('\n%s|> Map.merge(PressureSupport.review_feedback_tail(%s, source_path, %s, reasons: %s, key: %s))'
            % (close.group(1), m.group('src'), m.group('scope'), m.group('reasons'), m.group('key')))
    body = rest[:close.end() - 2 + 0]  # up to and including the closing brace line start
    seg = rest[:close.start()]
    seg = seg.rstrip().rstrip(',') if m.group('comma') == '' else seg
    out.append(seg + "\n" + close.group(1) + "}" + call + "\n")
    pos = m.end() + close.end()
open(path, "w").write("".join(out))
