#!/usr/bin/env python3 -I
"""C5g: delete the property-router clauses of the 14 spec-backed artifacts (JsonDocument builds
their schema from the spec, so the legacy per-field routing is dead for them)."""
import re
S = "packages/orbital_dynamics/lib/orbital_dynamics/schema/"
NAMES = [l.split("\t")[0] + ".v1" for l in open("refactor/scripts/C5g/specs.tsv")]
FILES = ["json_schema_property_router.ex", "operational_property_router.ex", "result_artifact_property_router.ex",
         "strategy_planning_property_router.ex", "timeline_report_property_router.ex"]
for f in FILES:
    lines = open(S + f).read().split("\n")
    out, i, removed = [], 0, 0
    while i < len(lines):
        if re.match(r"  def property\($|  def property\(field", lines[i]):
            j = i
            while lines[j] != "  end": j += 1
            block = lines[i:j + 1]
            head = "\n".join(block[:12])
            mine = [n for n in NAMES if '"%s"' % n in head.split(" do\n")[0] or '"%s"' % n in head.split(" do")[0]]
            if mine:
                guard = re.search(r"when contract_name in \[(.*?)\]", "\n".join(block), re.S)
                if guard:
                    names = re.findall(r'"([^"]+)"', guard.group(1))
                    keep = [n for n in names if n not in NAMES]
                    if keep:
                        new = "when contract_name in [%s]" % ", ".join('"%s"' % n for n in keep)
                        text = "\n".join(block)
                        text = text.replace(guard.group(0), new)
                        out.extend(text.split("\n"))
                    else:
                        removed += 1
                    # drop trailing blank line following a removed block
                    if not keep and i > 0 and j + 1 < len(lines) and lines[j + 1] == "": j += 1
                else:
                    removed += 1
                    if j + 1 < len(lines) and lines[j + 1] == "": j += 1
                i = j + 1
                continue
        out.append(lines[i]); i += 1
    open(S + f, "w").write("\n".join(out))
    print(f, "removed", removed)
