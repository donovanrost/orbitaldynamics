#!/usr/bin/env python3 -I
"""C5b: post-process generated specs: fix the Spec module name, inline source_window -> shared
fragment, and promote byte-identical fragments to one shared module."""
import os, re, sys, hashlib, collections
LIB = "packages/orbital_planning/lib/orbital_dynamics"
SHARED_NS = "OrbitalDynamics.Planning.ArtifactFragments"
SHARED_DIR = LIB + "/planning/artifact_fragments"
DRY = "--dry" in sys.argv
NAMES = {  # basename of the group's most common fragment -> shared module name
    "planned_activity_context": "ActivityContext",
    "replacement_protection_decision": "ProtectionDecision",
    "approval_rule_matches": "RuleMatches",
    "review_rows": "DiffRows",
    "review_applications": "TransitionApplications",
}
files = []
for dp, _, fs in os.walk(LIB):
    if dp.endswith("_spec"):
        files += [os.path.join(dp, f) for f in fs]
txt = {p: open(p).read().replace("OrbitalDynamics.Artifact.Spec", "Orbital.Artifact.Spec") for p in files}
def modname(t): return re.search(r"defmodule (\S+) do", t).group(1)
# 1. shared SourceWindow first, then inline source_window blocks use it
sw = None
by = collections.defaultdict(list)
for p, t in txt.items():
    if os.path.basename(p) == "source_window.ex":
        by[re.sub(modname(t), "M", t)].append(p)
assert len(by) == 1, "source_window fragments differ"
swfiles = next(iter(by.values()))
sw_mod = SHARED_NS + ".SourceWindow"
inline = re.compile(r"  field :source_window, :object do\n(?:    field [^\n]*\n)+  end\n")
for p, t in list(txt.items()):
    if inline.search(t) and os.path.basename(p) != "source_window.ex":
        txt[p] = inline.sub("  field :source_window, nested(%s)\n" % sw_mod, t)
for p, t in list(txt.items()):
    txt[p] = re.sub(r"nested\(OrbitalDynamics\.\w+\.\w+Spec\.SourceWindow\)", "nested(%s)" % sw_mod, t)
# 2. group identical fragments
def norm(p):
    t = txt[p]; parent = re.sub(r"\.[A-Z]\w*$", "", modname(t))
    t = t.replace(modname(t), "MOD").replace(parent + ".", "PARENT.")
    return t
roots = {p for p in txt if os.path.basename(p) == os.path.basename(os.path.dirname(p))[:-0] + ".ex" or os.path.basename(p) == os.path.basename(os.path.dirname(p)) + ".ex"}
groups = collections.defaultdict(list)
for p in txt:
    if p in roots: continue
    groups[hashlib.md5(norm(p).encode()).hexdigest()].append(p)
rename = {}
for h, ps in groups.items():
    if len(ps) < 2: continue
    c = collections.Counter(os.path.basename(p)[:-3] for p in ps).most_common(1)[0][0]
    bn = NAMES.get(c) or next((NAMES[os.path.basename(p)[:-3]] for p in ps if os.path.basename(p)[:-3] in NAMES), None)
    if not bn: bn = "".join(w.capitalize() for w in c.split("_"))
    bn = {"Rows": "OperationalTimelineRows", "ApprovalTransition": "TransitionDetail"}.get(bn, bn)
    full = SHARED_NS + "." + bn
    for p in ps: rename[modname(txt[p])] = full
    print(len(ps), bn, [os.path.basename(p) for p in ps][:3], file=sys.stderr)
    # canonical file content
    body = norm(ps[0])
    snake = re.sub(r"(?<!^)(?=[A-Z])", "_", bn).lower()
    first_parent = re.sub(r"\.[A-Z]\w*$", "", modname(txt[ps[0]]))
    rename["__file__" + full] = (SHARED_DIR + "/" + snake + ".ex", body.replace("MOD", full).replace("PARENT.", first_parent + "."), ps)
if DRY: sys.exit()
os.makedirs(SHARED_DIR, exist_ok=True)
rmfiles = set()
for k, v in list(rename.items()):
    if k.startswith("__file__"):
        path, body, ps = v
        if body.count(SHARED_NS + ".") and "PARENT" in body: pass
        for old, new in sorted(rename.items(), key=lambda kv: -len(kv[0])):
            if not old.startswith("__file__"):
                body = re.sub(re.escape(old) + r"\b", new, body)
        left = re.findall(r"nested\((OrbitalDynamics\.\w+\.\w+Spec\.\w+)\)", body)
        assert not left, (path, left)
        open(path, "w").write(body)
        rmfiles |= set(ps)
        del rename[k]
# shared body refs to sibling fragments (PARENT.X) must be shared modules too: handled below
shared_text = {}
for p in rmfiles: del txt[p]; os.remove(p)
# sw fragment
sw_path = SHARED_DIR + "/source_window.ex"
t = open(sw_path).read() if os.path.exists(sw_path) else None
for p in sorted(txt):
    t = txt[p]
    for old, new in sorted(rename.items(), key=lambda kv: -len(kv[0])):
        t = re.sub(re.escape(old) + r"\b", new, t)
    open(p, "w").write(t)
