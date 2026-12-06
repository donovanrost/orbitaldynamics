#!/usr/bin/env python3 -I
"""G1: assign every module of packages/orbital_dynamics/lib (and its tests) to a campaign-split target.

    python3 -I refactor/scripts/G1/split_model.py [--order inverted|planned] [--threshold N] [--write]

Method (file-level reference graph from graph_dump.exs, same resolver as D4's campaign_split_check):

1. Every file gets a *preferred* target from path rules (semantic home: V1 planner -> campaign, the
   evidence families and pressure/source-report/feedback code -> campaign_evidence, repair and
   strategy -> replanning, operator review / readiness / handoff manifest -> review, Cadence adapter
   -> cadence, facade/schema/mix/benchmark -> dynamics). Contracts go to the owner of their artifact.
2. Edges that point from a lower-ranked target to a higher-ranked one are "upward". For each upward
   callee the model either *sinks* it (moves the callee, with the part of its dependency closure that
   is also too high, down to the lowest caller's target) when that costs at most --threshold files
   and the callee is not an anchor (review/cadence/dynamics code, orchestration entry points), or
   records the edges as *cuts*: untanglings the carve (G2/G3) must perform.
3. Leaf files (nothing depends on them: contracts, specs, tests) are instead *raised* to the highest
   target they depend on.
Prints a summary; with --write also writes refactor/analysis/campaign_move_map.exs and
refactor/analysis/G1_*.txt.
"""
import argparse, collections, os, pathlib, subprocess, sys, json

REPO = pathlib.Path(__file__).resolve().parents[3]
PKG = REPO / "packages/orbital_dynamics"
CACHE = pathlib.Path(os.environ.get("G1_CACHE", "/tmp/g1_cache"))
sys.setrecursionlimit(100000)

ORDERS = {
    "planned": ["campaign", "campaign_evidence", "replanning", "review", "cadence", "dynamics"],
    "inverted": ["campaign_evidence", "campaign", "replanning", "review", "cadence", "dynamics"],
    # the order the edges support: review reads artifacts and evidence only, so it sits below the planners
    "recommended": ["campaign_evidence", "review", "cadence", "campaign", "replanning", "dynamics"],
}
PKGNAME = {
    "campaign": "orbital_campaign", "campaign_evidence": "orbital_campaign_evidence",
    "replanning": "orbital_replanning", "review": "orbital_review", "cadence": "orbital_cadence",
    "dynamics": "orbital_dynamics",
}
NS = {"campaign": "Campaign", "campaign_evidence": "CampaignEvidence", "replanning": "Replanning",
      "review": "Review", "cadence": "Cadence"}


def dump(kind):
    CACHE.mkdir(parents=True, exist_ok=True)
    out = CACHE / f"{kind}.tsv"
    args = ["elixir", str(REPO / "refactor/scripts/G1/graph_dump.exs"), "lib"] if kind == "lib" else \
           ["elixir", str(REPO / "refactor/scripts/G1/graph_dump.exs"), "test", "lib"]
    if not out.exists():
        with open(out, "w") as fh:
            subprocess.run(args, cwd=PKG, stdout=fh, check=True)
    return out


def load(path):
    files, edges = {}, []
    for line in open(path):
        p = line.rstrip("\n").split("\t")
        if p[0] == "F":
            files[p[1]] = p[2].split(",") if p[2] else []
        else:
            edges.append((p[1], p[2], int(p[3]), p[4]))
    return files, edges


# ---------------------------------------------------------------- preferred targets
CLS = {}
for l in open(REPO / "refactor/analysis/campaign_file_classification.txt"):
    p = l.split()
    if len(p) >= 3:
        CLS[p[2].lstrip("./")] = p[0]
BUCKET = {"objectives_scoring": "campaign", "other": "campaign", "strategy_branches": "replanning",
          "repair": "replanning", "pressure_risk_branches": "campaign_evidence",
          "replay_risk": "campaign_evidence", "source_reports": "campaign_evidence",
          "feedback": "campaign_evidence", "timeline_diff": "campaign_evidence"}
REVIEW_TOP = {"operator_review", "operational_readiness", "handoff_manifest", "timeline_feedback_report"}
DYN_TOP = {"schema", "benchmark", "operational_scale", "capability_catalog_spec", "spec_catalog",
           "study_result_artifact", "validation"}
ROW_FILES = {"review_rows.ex", "handoff_rows.ex", "policy_fields.ex", "provider_contention_review_rows.ex",
             "contact_review_rows.ex", "realized_activity_rows.ex"}


def contract_pref(name):
    n = name[:-3] if name.endswith(".ex") else name
    if n in ("central_catalog", "inference", "schema_operations_validation"):
        return "dynamics"
    if n.startswith("validation_"):
        return "campaign_evidence"  # shared fragments of the validation artifacts; users raise above them
    if n.startswith(("source_evidence", "source_status", "operational_feedback")):
        return "campaign_evidence"
    if n.startswith(("campaign_repair", "campaign_strategy", "strategy_", "branch_comparison", "plan_delta",
                     "invalidated_candidate")):
        return "replanning"
    if ("handoff" in n or n.startswith(("operational_", "operator_review", "scheduler_handoff", "quality_gate",
                                        "timeline_", "review_row", "suppression", "command_window_",
                                        "contact_review", "provider_counteroffer"))):
        return "review"
    return "campaign"


def pref(rel):
    p = rel.split("/")
    if p[0] == "mix" or len(p) == 1:
        return "dynamics"
    n = p[1]
    stem = n[:-3] if n.endswith(".ex") else n
    if stem in REVIEW_TOP:
        return "review"
    if stem == "cadence":
        return "cadence"
    if stem in DYN_TOP:
        return "dynamics"
    if stem == "contracts":
        return contract_pref(p[2]) if len(p) > 2 else "dynamics"
    if stem == "campaign_evidence":
        if p[-1] in ROW_FILES and len(p) > 3 and p[2] == "families":
            return "review"
        return "campaign_evidence"
    if stem in ("access_event_result_admission", "collection_latency_objective_type",
                "target_observation_objective_type", "constraint", "constraints"):
        return "campaign"
    if stem == "campaign_planner":
        if len(p) == 2:
            return "campaign"
        b = p[2]
        key = b if b.endswith(".ex") else b + ".ex"
        c = CLS.get(key)
        if c:
            return BUCKET[c]
        if b.startswith(("scheduler_handoff", "timeline_diff", "realized_statuses", "row_fields", "source_entries")):
            return "campaign_evidence"
        return "campaign"
    if stem == "candidate_refresh":
        if len(p) > 2 and p[2] in ("operational_feedback", "operational_feedback.ex", "source_report_summary",
                                   "source_report_summary.ex", "accepted_state_evidence",
                                   "accepted_state_evidence_authority.ex"):
            return "campaign_evidence"
        if len(p) > 3 and p[3] in ROW_FILES:
            return "campaign_evidence"
        return "campaign"
    return "dynamics"


ANCH_FILES = {
    "orbital_dynamics/candidate_refresh.ex", "orbital_dynamics/candidate_refresh/build.ex",
    "orbital_dynamics/candidate_refresh/runner.ex",
    "orbital_dynamics/campaign_planner/build_orchestration.ex", "orbital_dynamics/campaign_planner/build_artifact.ex",
    "orbital_dynamics/campaign_planner/hard_feasibility.ex", "orbital_dynamics/campaign_planner/local_search_selection.ex",
    "orbital_dynamics/campaign_planner/repair_orchestration.ex", "orbital_dynamics/campaign_planner/repair_artifact.ex",
    "orbital_dynamics/campaign_planner/strategy_orchestration.ex", "orbital_dynamics/campaign_planner/strategy_artifact.ex",
    "orbital_dynamics/campaign_planner.ex",
}
FORCED_CUT_FROM = {"orbital_dynamics/campaign_planner.ex"}


def is_contract(rel):
    return rel.startswith("orbital_dynamics/contracts/")


def solve(files, edges, order, threshold):
    rk = {t: i for i, t in enumerate(order)}
    adj = collections.defaultdict(set)
    rev = collections.defaultdict(set)
    for f, t, _, _ in edges:
        adj[f].add(t); rev[t].add(f)
    cur = {f: rk[pref(f)] for f in files}
    cuts = set()

    def anchor(f):
        return pref(f) in ("review", "cadence", "dynamics") or f in ANCH_FILES

    for _ in range(30):
        ups = [(f, t) for f, t, _, _ in edges
               if cur[f] < cur[t] and (f, t) not in cuts and not is_contract(f)]
        if not ups:
            break
        tg = collections.defaultdict(set)
        for f, t in ups:
            tg[t].add(f)
        for t, fs in tg.items():
            r = min(cur[f] for f in fs)
            seen, st = set(), [t]
            while st:
                x = st.pop()
                if x in seen:
                    continue
                if x != t and cur[x] <= r:
                    continue
                seen.add(x)
                st.extend(y for y in adj.get(x, ()) if (x, y) not in cuts)
            if anchor(t) or len(seen) > threshold or any(f in FORCED_CUT_FROM for f in fs):
                for f in fs:
                    cuts.add((f, t))
            else:
                cur[t] = r
    # contracts and other leaves (nothing outside the contracts depends on them) are raised, never cut
    leaves = [f for f in files if is_contract(f) or not rev.get(f)]
    changed = True
    while changed:
        changed = False
        for f in leaves:
            r = max([cur[f]] + [cur[d] for d in adj.get(f, ())])
            if r != cur[f]:
                cur[f] = r; changed = True
    raised = [f for f in leaves if cur[f] > rk[pref(f)]]
    raised_from = {f: pref(f) for f in raised}
    # drop cuts that raising resolved
    cuts = {(f, t) for f, t in cuts if cur[f] < cur[t]}
    return {f: order[r] for f, r in cur.items()}, cuts, raised


def newname(mod, tgt):
    if tgt == "dynamics" or not mod.startswith("OrbitalDynamics."):
        return mod
    segs = mod.split(".")[1:]
    ns = NS[tgt]
    if segs[0] == "CampaignEvidence":
        rest = segs[1:]
    elif segs[0] == "CampaignPlanner":
        rest = (["Planner"] + segs[1:]) if tgt == "campaign" else (segs[1:] or ["Planner"])
    elif segs[0] == "Cadence":
        rest = segs[1:]
    else:
        rest = segs
    return ".".join(["Orbital", ns] + rest)



# ---------------------------------------------------------------- outputs
def deps_of(files_by_target, tgt, lib_root, target):
    """Orbital.<Root> namespaces referenced by the files of one target (first segment only)."""
    import re
    roots = collections.Counter()
    for rel, t in tgt.items():
        if t != target:
            continue
        text = (lib_root / rel).read_text()
        for m in re.finditer(r"\bOrbital\.([A-Z][A-Za-z0-9]*)", text):
            roots[m.group(1)] += 1
    return roots


def lines_of(path):
    return sum(1 for _ in open(path, errors="replace"))


def test_assignment(tgt, order, files):
    """target of every test file = highest target among the lib files it (or its support helpers) uses."""
    rk = {t: i for i, t in enumerate(order)}
    tfiles, tedges = load(dump("test"))
    own = {f for f in tfiles if not f.startswith("LIB:")}
    uses, uses_nofacade, support = collections.defaultdict(set), collections.defaultdict(set), collections.defaultdict(set)
    facade_like = lambda lib: lib in ("orbital_dynamics.ex",) or lib.startswith(("mix/", "orbital_dynamics/schema", "orbital_dynamics/validation"))
    for f, t, _, _ in tedges:
        if f not in own:
            continue
        if t.startswith("LIB:"):
            uses[f].add(t[4:])
        elif t in own:
            support[f].add(t)
    def closure(f, seen=None):
        seen = seen if seen is not None else set()
        if f in seen:
            return set()
        seen.add(f)
        out = set(uses[f])
        for g in support[f]:
            out |= closure(g, seen)
        return out
    res = {}
    for f in sorted(own):
        libs = closure(f)
        if not libs:
            res[f] = ("lower", "lower")
            continue
        hi = max((rk[tgt[l]] for l in libs if l in tgt), default=None)
        nf = [rk[tgt[l]] for l in libs if l in tgt and not facade_like(l)]
        res[f] = (order[hi] if hi is not None else "lower", order[max(nf)] if nf else "lower")
    return res, tfiles


def modules_by_file(files, tfiles):
    return {**files, **{f: m for f, m in tfiles.items() if not f.startswith("LIB:")}}


def ex_term(x, indent=0):
    return json.dumps(x)


def write_map(path, order_name, order, files, tgt, tests, tfiles, cuts, raised):
    rn = {t: [] for t in order if t != "dynamics"}
    for f, mods in files.items():
        t = tgt[f]
        for m in mods:
            new = newname(m, t)
            if new != m:
                rn[t].append((m, new))
    trn = {t: [] for t in order if t != "dynamics"}
    for f, (t, _) in tests.items():
        if t in ("lower", "dynamics"):
            continue
        for m in tfiles[f]:
            new = newname(m, t)
            if new != m:
                trn[t].append((m, new))
    out = []
    w = out.append
    w("# G1 move map: every file under packages/orbital_dynamics/lib (and test/) -> target package.")
    w("# Generated by refactor/scripts/G1/split_model.py --order %s --write; do not edit by hand." % order_name)
    w("# Read by refactor/scripts/G1/campaign_split_check (chain/default/paths) and by G2/G3 (everything).")
    w("#")
    w("# `paths`: lib file (relative to packages/orbital_dynamics/lib) -> target. `renames`: old module -> new")
    w("# module per target (doubles as the rename map; modules that stay in :dynamics are not listed).")
    w("# `tests`: test file (relative to packages/orbital_dynamics/test) -> {target, target_if_facade_retargeted};")
    w("# :lower means the test references no module of this package (G4b moves it to the package it exercises).")
    w("# `cuts`: the upward edges the carve must untangle (see refactor/analysis/G1_split_report.md).")
    w("%{")
    w("  chain: [" + ", ".join(":" + t for t in order) + "],")
    w("  default: :dynamics,")
    w("  packages: %{" + ", ".join(f"{t}: \"{PKGNAME[t]}\"" for t in order) + "},")
    w("  paths: %{")
    items = sorted(files)
    for i, f in enumerate(items):
        w('    "%s" => :%s%s' % (f, tgt[f], "," if i < len(items) - 1 else ""))
    w("  },")
    w("  tests: %{")
    items = sorted(tests)
    for i, f in enumerate(items):
        a, b = tests[f]
        w('    "%s" => {:%s, :%s}%s' % (f, a, b, "," if i < len(items) - 1 else ""))
    w("  },")
    w("  renames: %{")
    keys = [t for t in order if t != "dynamics"]
    for k, t in enumerate(keys):
        w("    %s: [" % t)
        lst = sorted(set(rn[t]))
        for i, (a, b) in enumerate(lst):
            w('      {"%s", "%s"}%s' % (a, b, "," if i < len(lst) - 1 else ""))
        w("    ]%s" % ("," if k < len(keys) - 1 else ""))
    w("  },")
    w("  test_renames: %{")
    for k, t in enumerate(keys):
        w("    %s: [" % t)
        lst = sorted(set(trn[t]))
        for i, (a, b) in enumerate(lst):
            w('      {"%s", "%s"}%s' % (a, b, "," if i < len(lst) - 1 else ""))
        w("    ]%s" % ("," if k < len(keys) - 1 else ""))
    w("  },")
    w("  cuts: [")
    cl = sorted(cuts)
    for i, (f, t) in enumerate(cl):
        w('    {"%s", "%s"}%s' % (f, t, "," if i < len(cl) - 1 else ""))
    w("  ]")
    w("}")
    pathlib.Path(path).write_text("\n".join(out) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--order", default="recommended", choices=sorted(ORDERS))
    ap.add_argument("--threshold", type=int, default=70)
    ap.add_argument("--write", action="store_true", help="write refactor/analysis/campaign_move_map.exs")
    ap.add_argument("--map-out", help="write the map to this path instead")
    ap.add_argument("--stats", action="store_true")
    a = ap.parse_args()
    files, edges = load(dump("lib"))
    order = ORDERS[a.order]
    tgt, cuts, raised = solve(files, edges, order, a.threshold)
    print(a.order, dict(collections.Counter(tgt.values())), "cuts", len(cuts), "raised", len(raised))
    moved = collections.Counter((pref(f), tgt[f]) for f in files if tgt[f] != pref(f) and not is_contract(f))
    print("moved from preferred", sum(moved.values()), dict(moved))
    tests, tfiles = test_assignment(tgt, order, files)
    print("tests", dict(collections.Counter(t for t, _ in tests.values())))
    out = a.map_out or (str(REPO / "refactor/analysis/campaign_move_map.exs") if a.write else None)
    if out:
        write_map(out, a.order, order, files, tgt, tests, tfiles, cuts, raised)
        print("wrote", out)


if __name__ == "__main__":
    main()
