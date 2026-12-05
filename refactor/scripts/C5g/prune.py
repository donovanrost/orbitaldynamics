#!/usr/bin/env python3 -I
"""C5g: carry the embedded evidence structures the old validators never enforced as exported-schema
data (`schema:`), not as derived checks. Real products embed copies of source rows (planned and
realized activities with malformed inputs preserved for review, source_* rows, ...) that violate the
advertised row schemas; the hand-written row validators (reached through the bridge) are the only
check that ever ran on them. Declaring them as derived checks rejected ~100 real, product-built
artifacts (see the node report). The exported schema is unchanged.

* operator_review_package.v1 / cadence_import_manifest.v1: `rows` is `:list` + the old `rows` schema.
* timeline_feedback_report.v1: row `planned_activity` / `realized_activity` are `:map` + their old schema.
Fragment modules that no longer have a referrer are deleted."""
import json, os, re
LIB = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/"
TMP = "/private/tmp/claude-501/c5g/"
def base(name): return json.load(open(TMP + name + ".schema.json"))
def dump(path, obj):
    with open(path, "w") as f: json.dump(obj, f, sort_keys=True, ensure_ascii=False, separators=(",", ":"))
def attr(var, file):
    return ('  @%s_path Path.join(__DIR__, "%s")\n  @external_resource @%s_path\n'
            '  @%s @%s_path |> File.read!() |> JSON.decode!()\n\n') % (var, file, var, var, var)
def insert_before_first_field(path, text):
    t = open(path).read()
    i = t.index("\n  schema_contract_field()") + 1 if "schema_contract_field()" in t else re.search(r"^  field ", t, re.M).start()
    open(path, "w").write(t[:i] + text + t[i:])
def sub(path, old, new):
    t = open(path).read()
    assert old in t, (path, old)
    open(path, "w").write(t.replace(old, new, 1))

for name, root in (("operator_review_package", "package_spec.ex"), ("cadence_import_manifest", "manifest_spec.ex")):
    d = LIB + name + "_spec/"
    dump(d + "rows.schema.json", base(name)["properties"]["rows"])
    p = d + root
    t = open(p).read()
    m = re.search(r"  field :rows, list_of\(nested\([\w.]+\)\), required: true\n", t)
    assert m, p
    open(p, "w").write(t.replace(m.group(0), "  field :rows, :list, required: true, schema: @rows_schema\n"))
    insert_before_first_field(p, attr("rows_schema", "rows.schema.json"))

d = LIB + "timeline_feedback_report_spec/"
row = base("timeline_feedback_report")["properties"]["rows"]["items"]["properties"]
for f in ("planned_activity", "realized_activity"):
    dump(d + f + ".schema.json", row[f])
    sub(d + "rows.ex", "  field :%s, nested(OrbitalDynamics.TimelineFeedback.ReportSpec.%s)\n" % (f, "".join(w.capitalize() for w in f.split("_"))),
        "  field :%s, :map, schema: @%s_schema\n" % (f, f))
insert_before_first_field(d + "rows.ex", attr("planned_activity_schema", "planned_activity.schema.json") + attr("realized_activity_schema", "realized_activity.schema.json"))

# delete fragment files nobody references any more (per spec directory)
names = [l.split("\t")[0] for l in open("refactor/scripts/C5g/specs.tsv")]
for n in names:
    d = LIB + n + "_spec/"
    files = {f: open(d + f).read() for f in os.listdir(d) if f.endswith(".ex")}
    mod = {f: re.search(r"defmodule (\S+) do", t).group(1) for f, t in files.items()}
    root = next(f for f, t in files.items() if ('contract: "%s.v1"' % n) in t)
    keep, todo = {root}, [root]
    while todo:
        cur = todo.pop()
        for f in files:
            if f not in keep and re.search(re.escape(mod[f]) + r"\b", files[cur]):
                keep.add(f); todo.append(f)
    for f in files:
        if f not in keep:
            os.remove(d + f); print("pruned", n, f)
