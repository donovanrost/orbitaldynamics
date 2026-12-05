#!/usr/bin/env python3 -I
"""D4 item 3: flip the planner's `{report, source_path}` entries (and the `{row, source_path}`
row tuples built from them) to `{source_path, report}`, the collect registry's order.

Swaps every two-element tuple pattern or construction `{x, source_path}` / `{x, _source_path}` /
`{x, path}` under campaign_planner/ (except source_entries.ex, edited by hand), then prints the
files touched.
"""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parents[3] / "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner"
pat = re.compile(r"\{(_?[a-z][a-z_0-9]*), (_?(?:source_)?path)\}")
for f in sorted(root.rglob("*.ex")):
    if f.name == "source_entries.ex":
        continue
    s = f.read_text()
    n = pat.sub(lambda m: "{%s, %s}" % (m.group(2), m.group(1)), s)
    if n != s:
        f.write_text(n)
        print(f.relative_to(root))
