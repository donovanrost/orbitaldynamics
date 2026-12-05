#!/usr/bin/env python3 -I
"""C4: transitive xref closure of every contract's validator code, per artifact.

For each artifact registered by packages/orbital_dynamics (registry `validate_contract/3`
clauses, plus Spec/Group modules) the script

  1. maps the artifact to a subject package (seed: refactor/analysis/*.txt, verified by
     grepping producers: which package's non-contract code mentions the artifact name);
  2. takes the files named in the artifact's validator clause as seeds and walks the
     file-level `mix xref graph` of packages/orbital_dynamics;
  3. reports the campaign-layer files (layers.exs `:campaign` paths, minus the
     `contract_registry` behaviour) and campaign-owned contract files the walk reaches,
     and the boundary edge (last contract file -> campaign file) that causes each.

Edges INTO `*_registry_contracts.ex` files are data lookups (`contracts/0`, required_fields);
the walk records the registry file but does not expand through it, because a registry file
holds the `validate_contract` clauses of all its sibling artifacts (DEC-C4-1).

Usage (from the repo root, after `mix compile` in packages/orbital_dynamics):
    python3 -I refactor/scripts/C4/contract_closure.py [--json OUT] [--quiet]
Exit status 1 if any target artifact still reaches a campaign file.
"""
import json, os, re, subprocess, sys, tempfile
from collections import defaultdict, deque

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
PKG = os.path.join(ROOT, "packages", "orbital_dynamics")
LIB = os.path.join(PKG, "lib")
OWNER = os.path.join(ROOT, "refactor", "analysis", "contract_owner_packages.txt")
PLANNING_PRODUCED = os.path.join(ROOT, "refactor", "analysis", "planning_produced_artifacts.txt")

CAMPAIGN_CONTRACT_PREFIXES = (
    "campaign_", "candidate_refresh_", "cadence_", "operator_review_",
    "operational_readiness_", "timeline_feedback_", "recommendation_risk_",
)


def campaign_paths():
    text = open(os.path.join(PKG, "layers.exs")).read()
    m = re.search(r"\{:campaign,\s*\[.*?paths:\s*\[(.*?)\]", text, re.S)
    paths = re.findall(r'"([^"]+)"', m.group(1))
    return [p for p in paths if p != "orbital_dynamics/contract_registry"]


def is_campaign_file(f, cpaths):
    rel = f[len("lib/"):]
    return any(rel == p + ".ex" or rel.startswith(p + "/") or rel.startswith(p + ".") for p in cpaths)


def is_campaign_contract_file(f):
    base = os.path.basename(f)
    return f.startswith("lib/orbital_dynamics/contracts/") and base.startswith(CAMPAIGN_CONTRACT_PREFIXES)


def xref_graph():
    out = os.path.join(tempfile.mkdtemp(prefix="c4xref"), "graph.dot")
    subprocess.run(["mix", "xref", "graph", "--format", "dot", "--output", out],
                   cwd=PKG, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    g = defaultdict(set)
    for line in open(out):
        m = re.match(r'\s*"([^"]+)" -> "([^"]+)"', line)
        if m:
            g[m.group(1)].add(m.group(2))
    return g


def module_files():
    mod2file, files = {}, []
    for dp, _, fs in os.walk(LIB):
        for fn in fs:
            if fn.endswith(".ex"):
                p = os.path.join(dp, fn)
                rel = os.path.relpath(p, PKG)
                files.append(rel)
                for m in re.finditer(r"^\s*defmodule\s+([\w.]+)\s+do", open(p).read(), re.M):
                    mod2file.setdefault(m.group(1), rel)
    return mod2file, files


def alias_map(text):
    amap = {}
    for m in re.finditer(r"^\s*alias\s+([\w.]+)\.\{([^}]*)\}", text, re.M):
        for n in re.findall(r"[\w.]+", m.group(2)):
            amap[n.split(".")[0]] = m.group(1) + "." + n
    for m in re.finditer(r"^\s*alias\s+([\w.]+)(?:,\s*as:\s*(\w+))?\s*$", text, re.M):
        amap[m.group(2) or m.group(1).split(".")[-1]] = m.group(1)
    return amap


def refs(text, amap, mod2file):
    found = set()
    for m in re.finditer(r"\b[A-Z][\w]*(?:\.[A-Z][\w]*)*", text):
        name = m.group(0)
        head, _, rest = name.partition(".")
        full = amap.get(head)
        cands = [name]
        if full:
            cands.insert(0, full + ("." + rest if rest else ""))
        for c in cands:
            parts = c.split(".")
            while parts:
                if ".".join(parts) in mod2file:
                    found.add(mod2file[".".join(parts)])
                    break
                parts = parts[:-1]
            else:
                continue
            break
    return found


def artifact_seeds(files, mod2file):
    """artifact -> set of seed files (the validator files named by its clause)."""
    seeds, registry_of = defaultdict(set), {}
    for rel in files:
        if not rel.startswith("lib/orbital_dynamics/contracts/"):
            continue
        text = open(os.path.join(PKG, rel)).read()
        amap = alias_map(text)
        clauses = list(re.finditer(r'^\s*def validate_contract\(\s*"([^"]+)"', text, re.M))
        for i, m in enumerate(clauses):
            end = clauses[i + 1].start() if i + 1 < len(clauses) else len(text)
            body = text[m.start():end]
            body = re.sub(r"\n  end\b.*", "\n", body, flags=re.S) if i + 1 == len(clauses) else body
            seeds[m.group(1)] |= (refs(body, amap, mod2file) - {rel})
            registry_of[m.group(1)] = rel
        # Spec / Spec.Group modules: the file itself is the seed.
        for m in re.finditer(r'use Orbital\.Artifact\.Spec,[^"]{0,200}?contract:\s*"([^"]+)"', text):
            seeds[m.group(1)].add(rel)
            registry_of.setdefault(m.group(1), rel)
    return seeds, registry_of


def owner_seed():
    own = {}
    for line in open(OWNER):
        n, _, rest = line.strip().partition(": ")
        own[n] = rest.split()
    return own


def producers(names):
    """artifact name -> set of package dirs whose non-contract lib code mentions it."""
    res = defaultdict(set)
    pat = re.compile(r'"([a-z][a-z0-9_]*\.v\d+)"')
    for pkg in sorted(os.listdir(os.path.join(ROOT, "packages"))):
        lib = os.path.join(ROOT, "packages", pkg, "lib")
        for dp, _, fs in os.walk(lib):
            if "/contracts" in dp or "/schema" in dp:
                continue
            for fn in fs:
                if not fn.endswith(".ex"):
                    continue
                for n in pat.findall(open(os.path.join(dp, fn)).read()):
                    if n in names:
                        kind = pkg
                        if pkg == "orbital_dynamics":
                            rel = os.path.relpath(os.path.join(dp, fn), PKG)
                            kind = "dynamics:campaign" if is_campaign_file(rel, CPATHS) else "dynamics:other"
                        res[n].add(kind)
    return res


def classify(name, own, planning_produced, prods):
    """core | planning | campaign | harness.

    Seed: planning_produced_artifacts.txt -> planning; contract_owner_packages.txt whose lowest
    package is `core` -> core. A name the owner file puts at `planning` but that no planning
    code produces (a planning-layer consumer of a campaign artifact, e.g.
    operator_review_package.v1) is campaign-owned. The producer grep (`prods`) is evidence only:
    it is printed for every disagreement but does not change the class, because lower packages
    mention names they merely accept (study manifests, model validation).
    """
    toks = own.get(name, [])
    p = prods.get(name, set())
    if name in planning_produced:
        low = [k for k in p if k not in ("orbital_dynamics", "orbital_planning") and not k.startswith("dynamics:")]
        return "core" if (low and "orbital_planning" not in p) else "planning"
    if toks[:1] == ["core"]:
        return "core"
    if "campaign" in toks or toks[:1] == ["planning"]:
        return "campaign"
    return "harness"


def producer_check(name, cls, prods):
    p = prods.get(name, set())
    low = [k for k in p if k not in ("orbital_dynamics", "orbital_planning") and not k.startswith("dynamics:")]
    if cls == "planning" and "orbital_planning" not in p:
        return "no orbital_planning producer mention"
    if cls == "core" and not low:
        return "no lower-package producer mention"
    if cls == "campaign" and "orbital_planning" in p and "dynamics:campaign" in p:
        return "mentioned in planning and campaign (consumer in planning)"
    return None


def walk(seeds, graph, is_registry, is_camp, registries=None):
    """BFS from seeds; returns {campaign_file: chain}. Registry files reached are added to
    `registries` (data lookups, not expanded)."""
    prev, dq, hits = {}, deque(), {}
    for s in seeds:
        prev[s] = None
        dq.append(s)
    while dq:
        f = dq.popleft()
        if f not in seeds and not is_registry(f) and is_camp(f):
            chain, x = [], f
            while x is not None:
                chain.append(x)
                x = prev[x]
            chain.reverse()
            hits[f] = chain
            continue  # do not expand beyond the first campaign file
        if is_registry(f) and f not in seeds:
            if registries is not None:
                registries.add(f)
            continue
        for t in sorted(graph.get(f, ())):
            if t not in prev:
                prev[t] = f
                dq.append(t)
    # seeds that are themselves campaign files
    for s in seeds:
        if is_camp(s) and not is_registry(s):
            hits.setdefault(s, [s])
    return hits


CPATHS = campaign_paths()


def main():
    quiet = "--quiet" in sys.argv
    jout = sys.argv[sys.argv.index("--json") + 1] if "--json" in sys.argv else None
    graph = xref_graph()
    mod2file, files = module_files()
    seeds, registry_of = artifact_seeds(files, mod2file)
    own = owner_seed()
    planning_produced = {l.strip() for l in open(PLANNING_PRODUCED) if l.strip()}
    prods = producers(set(own) | set(seeds))
    cls = {n: classify(n, own, planning_produced, prods) for n in sorted(set(own) | set(seeds))}

    is_registry = lambda f: f.endswith("_registry_contracts.ex")
    campaign_entry = set()
    for n, c in cls.items():
        if c == "campaign":
            campaign_entry |= {s for s in seeds.get(n, ()) if not is_registry(s)}
    for n, c in cls.items():
        if c != "campaign":
            campaign_entry -= seeds.get(n, set())
    is_camp = lambda f: is_campaign_file(f, CPATHS) or is_campaign_contract_file(f) or f in campaign_entry
    kind = lambda f: ("campaign" if is_campaign_file(f, CPATHS) else "campaign_contract")

    campaign_registry = {registry_of[n] for n, c in cls.items() if c == "campaign" and n in registry_of} - \
        {registry_of[n] for n, c in cls.items() if c != "campaign" and n in registry_of}
    report, edges, reg_lookups = {}, defaultdict(set), {}
    for n in sorted(cls):
        if cls[n] not in ("core", "planning") or n not in seeds:
            continue
        regs = set()
        hits = walk(seeds[n], graph, is_registry, is_camp, regs)
        campaign_regs = sorted(r for r in regs if is_campaign_contract_file(r) or r in campaign_registry)
        if campaign_regs:
            reg_lookups[n] = campaign_regs
        report[n] = {"subject": cls[n], "seeds": sorted(seeds[n]),
                     "campaign_reached": {f: {"kind": kind(f), "via": [c for c in ch]} for f, ch in sorted(hits.items())}}
        for f, ch in hits.items():
            if len(ch) >= 2:
                edges[(ch[-2], f)].add(n)
            else:
                edges[(f, f)].add(n)

    targets = [n for n in cls if cls[n] in ("core", "planning")]
    unmapped = [n for n in targets if n not in seeds]
    dirty = {n: r for n, r in report.items() if r["campaign_reached"]}
    camp_files = {f for r in report.values() for f in r["campaign_reached"] if kind(f) == "campaign"}
    summary = {
        "artifacts_total": len(cls),
        "by_subject": {k: sum(1 for v in cls.values() if v == k) for k in ("core", "planning", "campaign", "harness")},
        "targets": len(targets), "targets_with_seeds": len(report),
        "targets_reaching_campaign": len(dirty),
        "campaign_impl_files_reached": len(camp_files),
        "boundary_edges": len(edges),
        "targets_with_empty_seeds": sorted(n for n in targets if n in seeds and not seeds[n]),
        "campaign_registry_data_lookups": {f: sorted(a for a, fs in reg_lookups.items() if f in fs)
                                           for f in sorted({f for fs in reg_lookups.values() for f in fs})},
        "unmapped_targets_no_clause_in_dynamics": unmapped,
    }
    if not quiet:
        print(json.dumps(summary, indent=2))
        print("\nBoundary edges (contract file -> campaign file) [artifacts]:")
        for (a, b), arts in sorted(edges.items(), key=lambda kv: (-len(kv[1]), kv[0])):
            print(f"  {a.replace('lib/orbital_dynamics/', '')} -> {b.replace('lib/orbital_dynamics/', '')}  [{len(arts)}] {', '.join(sorted(arts)[:4])}{' ...' if len(arts) > 4 else ''}")
        print("\nPer artifact:")
        for n, r in sorted(dirty.items()):
            print(f"  {n} ({r['subject']}): " + "; ".join(sorted(os.path.basename(f) for f in r["campaign_reached"])))
        print("\nSubject-package verification (seed vs producer grep):")
        for n in sorted(cls):
            msg = producer_check(n, cls[n], prods)
            if msg:
                print(f"  {n}: class={cls[n]} seed={own.get(n, [])} producers={sorted(prods.get(n, []))}: {msg}")
    if jout:
        json.dump({"summary": summary, "report": report, "classes": cls,
                   "edges": {f"{a} -> {b}": sorted(v) for (a, b), v in edges.items()}}, open(jout, "w"), indent=1, sort_keys=True)
    return 1 if dirty else 0


if __name__ == "__main__":
    sys.exit(main())
