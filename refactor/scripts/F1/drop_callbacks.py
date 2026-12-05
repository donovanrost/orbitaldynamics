#!/usr/bin/env python3 -I
"""F1 step 5: drop pure-helper callback arguments (&Encoding.x/1 and local captures) from Activity.Normalize policy calls."""
import os, re
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))

def split_args(s, start):
    """s[start] is just after '('. Returns (list of (a,b) spans, end index of ')')."""
    depth, i, a, spans, instr = 0, start, start, [], None
    while True:
        c = s[i]
        if instr:
            if c == "\\": i += 1
            elif c == instr: instr = None
        elif c == '"': instr = '"'
        elif c in "([{": depth += 1
        elif c in ")]}":
            if depth == 0:
                spans.append((a, i)); return spans, i
            depth -= 1
        elif c == "," and depth == 0:
            spans.append((a, i)); a = i + 1
        i += 1

# (qualified call suffix, indices to drop)
RULES = {
    "FieldValuePolicy.first_number": [2],
    "FieldValuePolicy.first_number_or_scalar": [2],
    "IdentityPolicy.activity_id": [1],
    "IdentityPolicy.timeline_id": [1, 2],
    "NumericNormalizationPolicy.normalize_time": [3],
    "NumericNormalizationPolicy.normalize": [1],
    "ContactDirectionNormalizationPolicy.normalize_activity": [1],
    "ContactDirectionNormalizationPolicy.normalize": [1],
    "BooleanPolicy.approved?": [1, 2],
    "OptionalInputPolicy.convert": [1],
}
pat = re.compile(r"OrbitalDynamics\.Activity\.Normalize\.(" + "|".join(re.escape(k) for k in sorted(RULES, key=len, reverse=True)) + r")\(")
changed = 0
for base in ("packages",):
    for dp, dn, fn in os.walk(os.path.join(ROOT, base)):
        dn[:] = [d for d in dn if d not in ("_build", "deps", ".git")]
        for f in fn:
            if not f.endswith(".ex"): continue
            p = os.path.join(dp, f); s = open(p).read(); orig = s
            pos = 0
            while True:
                m = pat.search(s, pos)
                if not m: break
                spans, end = split_args(s, m.end())
                drop = RULES[m.group(1)]
                keep = [s[a:b] for k, (a, b) in enumerate(spans) if k not in drop]
                new = ",".join(keep).rstrip()
                s = s[:m.end()] + new + s[end:]
                pos = m.end()
            if s != orig:
                open(p, "w").write(s); changed += 1; print(os.path.relpath(p, ROOT))
print(changed)
