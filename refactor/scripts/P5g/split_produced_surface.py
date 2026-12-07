#!/usr/bin/env python3 -I
"""P5g: split CampaignStrategyProducedSurfaceContracts into section modules.

Roots of each section module are the `validate/2` pipeline steps it owns; every function (and
module attribute) reachable only from one section lives there, functions reachable from several
move to `Support`; `EventFacets` holds the per-facet event-summary validators. Functions called
across modules become public and are imported. Usage: split_produced_surface.py [--dry]"""
import re, sys, collections, os
BASE = "packages/orbital_replanning/lib/orbital/replanning/contracts/"
SRC = BASE + "campaign_strategy_produced_surface_contracts.ex"
PREFIX = "Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts"
DRY = "--dry" in sys.argv
sys.argv = ["x", SRC]
exec(open("refactor/scripts/P5g/analyze_split.py").read().split("if __name__")[0])

# --- pipeline chunks of validate/2 ------------------------------------------
vitem = funs["validate"][0]
vtext = lines[vitem["start"]:vitem["end"]]
vs = "\n".join(vtext)
pipe = vs.split("\n    issues\n", 1)[1] if "\n    issues\n" in vs else None
chunks = re.split(r"\n    \|> ", "    |> " + pipe.rstrip().rsplit("\n  end", 1)[0].lstrip()[3:])
chunks = [c.strip() for c in re.split(r"\n    \|> ", "\n" + pipe.rstrip().rsplit("\n  end", 1)[0]) if c.strip()]
def step_name(c):
    m = re.match(r"(validate_\w+)\(", c)
    return m.group(1) if m else None
names = [step_name(c) for c in chunks]

SECTIONS = collections.OrderedDict([
    ("RecommendationEvidence", (1, 9)),
    ("EventSummary", (9, 11)),
    ("BranchEvidence", (11, 15)),
    ("ResourceProjection", (15, 20)),
    ("FeedbackEvidence", (20, 25)),
    ("RepairEvidence", (25, 28)),
    ("ReportSurfaces", (28, None)),
])
# chunk 0 is validate_optional_stable_ids (stays in the entry module)
section_steps = {s: chunks[a:b] for s, (a, b) in SECTIONS.items()}
EVENT = "capacity_pack event_downlink execution_uncertainty operational_event operational_readiness station_reservation_conflict station_reservation".split()
TIMELINE = "timeline_activity_lifecycle_state timeline_lifecycle_state timeline_publication timeline_activity_precondition timeline_dependency_impact timeline_integrity timeline_preservation".split()
FACET_GROUPS = {"EventFacets": ["validate_branch_comparison_%s_fields" % f for f in EVENT],
                "TimelineFacets": ["validate_branch_comparison_%s_fields" % f for f in TIMELINE] + ["validate_branch_comparison_filtered_event_fields"]}
facet_roots = [r for g in FACET_GROUPS.values() for r in g]

section_roots = {s: [step_name(c) for c in cs if step_name(c)] for s, cs in section_steps.items()}
fixed = {n: g for g, rs in FACET_GROUPS.items() for n in rs}

def closure(root, stop, seen):
    for c in calls[root]:
        if c not in seen and c not in stop:
            seen.add(c); closure(c, stop, seen)
reach = collections.defaultdict(set)
for s, roots in section_roots.items():
    for r in roots:
        seen = {r}
        closure(r, set(fixed), seen)
        for x in seen: reach[x].add(s)
for r in facet_roots:
    seen = {r}
    closure(r, set(facet_roots) - {r}, seen)
    for x in seen: reach[x].add(fixed[r])
owner = {}
for n in funs:
    if n == "validate": continue
    s = reach.get(n, set())
    if len(s) == 1: owner[n] = next(iter(s))
    elif len(s) > 1: owner[n] = "Support"
    else: raise SystemExit("unreached " + n)
# attrs
attr_owner = {}
def attr_deps(a): return {b for b in attrs if b != a and re.search(r"@%s\b" % b, "\n".join(text(i) for i in attrs[a]))}
users = collections.defaultdict(set)
for n, used in attr_use.items():
    if n in owner:
        for a in used: users[a].add(owner[n])
changed = True
while changed:
    changed = False
    for a in attrs:
        for b in attr_deps(a):
            before = len(users[b]); users[b] |= users[a]
            if len(users[b]) != before: changed = True
for a in [a for a in attrs if a != "moduledoc"]:
    u = users.get(a, set())
    if len(u) == 0: print("UNUSED attr", a)
    elif len(u) > 1: raise SystemExit("shared attr %s %s" % (a, u))
    else: attr_owner[a] = next(iter(u))

mods = list(SECTIONS) + list(FACET_GROUPS) + ["Support"]
def msize(m):
    return sum(i["end"] - i["start"] for n, its in funs.items() if owner.get(n) == m for i in its) + \
           sum(i["end"] - i["start"] for a, its in attrs.items() if attr_owner.get(a) == m for i in its)
for m in mods: print(m, msize(m))
if DRY: raise SystemExit

# cross-module calls
public = set()
needs = collections.defaultdict(set)
for n, c in calls.items():
    for m_ in [owner.get(n)] if n != "validate" else []:
        for t in c:
            if owner[t] != m_:
                public.add(t); needs[m_].add(owner[t])
header_end = min(i["start"] for its in list(funs.values()) + [v for k, v in attrs.items() if k != "moduledoc"] for i in its)
header = "\n".join(lines[1:header_end]).strip("\n")  # alias/import lines (moduledoc dropped below)
header = re.sub(r"  @moduledoc false\n", "", header).strip("\n")

def emit_item(i, make_public):
    t = "\n".join(lines[i["start"]:i["end"]]).rstrip("\n")
    if i["kind"] == "fun" and make_public:
        t = re.sub(r"^(  )defp ", r"\1def ", t, flags=re.M)
    return t
DOCS = {
 "RecommendationEvidence": "branch metadata, ranked-branch eligibility, recommended-branch evidence, branch comparison identity and assumptions, and the strategy ranking comparison and Pareto frontier evidence",
 "EventSummary": "the branch comparison target identity and the event summary rows",
 "TimelineFacets": "the timeline facets of the branch comparison event summary (lifecycle state, publication, preconditions, dependency impact, integrity and preservation)",
 "EventFacets": "the per-facet field validators of the branch comparison event summary (capacity pack, downlink, execution uncertainty, operational readiness, station reservations, timeline lifecycle and publication)",
 "BranchEvidence": "the branch comparison score, operational, risk classification and resource impact evidence",
 "ResourceProjection": "the branch comparison resource projection summary, aggregates, availability, peaks and first resource pressure context",
 "FeedbackEvidence": "the branch comparison feedback, priority commitment, downlink completion, coverage and revisit and collection latency evidence",
 "RepairEvidence": "the branch comparison repair score, repair link selection and repair constraint evidence",
 "ReportSurfaces": "the source provenance, the optional embedded report surfaces and the operational feedback provenance",
 "Support": "helpers shared by the section modules",
}
outdir = BASE + "campaign_strategy_produced_surface_contracts/"
os.makedirs(outdir, exist_ok=True)
def snake(m): return re.sub(r"(?<!^)(?=[A-Z])", "_", m).lower()
files = {}
for m in mods:
    parts = []
    imports = "\n".join("  import %s.%s" % (PREFIX, o) for o in sorted(needs[m]))
    body = []
    for a, its in attrs.items():
        if attr_owner.get(a) == m:
            body += [(its[0]["start"], emit_item(i, False)) for i in its]
    for n, its in funs.items():
        if owner.get(n) == m:
            body += [(i["start"], emit_item(i, n in public)) for i in its]
    if m in section_steps:
        pipeline = "\n".join("    |> " + c for c in section_steps[m])
        body.append((-1, "  def validate(issues, artifact) do\n    issues\n%s\n  end" % pipeline))
    body.sort(key=lambda x: x[0])
    attrs_text = [t for k, t in body if t.lstrip().startswith("@")]
    code = [t for k, t in body if not t.lstrip().startswith("@")]
    src = "defmodule %s.%s do\n  @moduledoc \"\"\"\n  Replay rules of `campaign_strategy.v4` for %s.\n  \"\"\"\n\n%s\n\n%s%s\n\n%s\nend\n" % (
        PREFIX, m, DOCS[m], header, (imports + "\n\n") if imports else "", "\n".join(attrs_text) if attrs_text else "", "\n\n".join(code))
    files[outdir + snake(m) + ".ex"] = src
entry_steps = [chunks[0]] + ["%s.validate(artifact)" % s for s in SECTIONS]
entry = '''defmodule %s do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` over the produced surfaces of a strategy artifact:
  branch comparison evidence, ranking and Pareto evidence, embedded report surfaces and
  operational feedback provenance. Each section lives in its own module under this namespace;
  this entry runs them in a fixed order.
  """

  alias Orbital.Artifact.StableIdValidation
  alias %s.{%s}

  def validate(issues, artifact) do
    issues
%s
  end
end
''' % (PREFIX, PREFIX, ", ".join(sorted(SECTIONS)), "\n".join("    |> " + c for c in entry_steps))
for p, s in files.items(): open(p, "w").write(s)
open(SRC, "w").write(entry)
