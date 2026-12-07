"""Move the {:field, ...} rows of CampaignRepairSpec.Checks @declared_checks into `check:` options
of the spec fields; the {:value, ...} rows become pipeline steps; {:artifact, M} rows stay as a
short module list. Run from the repo root."""
import re, sys
base = "packages/orbital_replanning/lib/orbital/replanning/"
cp = base + "contracts/campaign_repair_spec/checks.ex"
sp = base + "campaign_repair_spec.ex"
c = open(cp).read()
m = re.search(r"  # Steps of `validate/2`.*?  @declared_checks \[\n(.*?)\n  \]\n", c, re.S)
body = m.group(1)
entries = re.findall(r"\{:(field|value|artifact),\s*([^{}]*?)\}(?=,\s*\{|\s*$)", body, re.S)
fields, values, arts = [], [], []
for kind, rest in entries:
    parts = [p.strip() for p in rest.split(",")]
    if kind == "field": fields.append((parts[0].strip('"'), parts[1], parts[2]))
    elif kind == "value": values.append((parts[0].strip('"'), parts[1], parts[2]))
    else: arts.append(parts[0])
print(len(fields), len(values), len(arts), file=sys.stderr)
s = open(sp).read()
left = []
for name, mod, fun in fields:
    pat = re.compile(r"^(  field :%s, :(?:map|list))$" % re.escape(name), re.M)
    if pat.search(s):
        s = pat.sub(lambda mm: "%s, check: {%s, %s}" % (mm.group(1), mod, fun), s, 1)
    else:
        left.append((name, mod, fun))
open(sp, "w").write(s)
for l in left: print("MANUAL", l)
# rewrite checks
vsteps = "".join("    |> %s.%s(Map.get(artifact, \"%s\"))\n" % (mod, fun.lstrip(":"), name) for name, mod, fun in values)




# Second half (applied inline in the node): the five {:value, ...} rows became pipeline steps
# `|> Mod.fun(Map.get(artifact, "field"))` before `run_artifact_checks/2`, the {:artifact, M} rows
# stayed as the `@artifact_checks` module list, and the seven fields printed as MANUAL above
# (object / nested / list_of declarations) got their `check:` option by hand.
