"""D3b step 2: delete delegation facades and merge timeline_diff micro-modules.

Run from the worktree root after strip_callbacks.py.  Idempotent only on a fresh
checkout of the strip_callbacks result.
"""
import glob, os, re, sys

CP = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/"
NS = "OrbitalDynamics.CampaignPlanner."
ROOTS = ["packages/orbital_dynamics/lib", "packages/orbital_dynamics/test"]

GROUPS = {
    "TimelineDiffFields": ["FieldValues", "ActivityFields", "StatusTransitionFields"],
    "TimelineDiffObservationFields": [
        "ObservationLightingFields", "ObservationLightingAssessment", "ObservationLightingConditionFields",
        "ObservationLightingConditionSeverity", "ObservationLightingEclipseFields",
        "ObservationPointingFields", "ObservationPointingAssessment", "ObservationPointingLookupFields",
        "ObservationPointingTelemetryFields", "ObservationPointingStatusClassification",
        "ObservationAttitudeLookupFields", "ObservationAttitudeTelemetryFields",
        "ObservationPriorityFields", "ObservationPriorityMetadataFields",
        "ObservationQualityFields", "ObservationQualityMetricFields",
    ],
    "TimelineDiffObservationIdentity": [
        "ObservationIdentityFields", "ObservationProductIdentityFields", "ObservationProductIdentityLookupFields",
        "ObservationTargetIdentityFields", "ObservationIdentityEvents", "ObservationProductIdentityEvents",
        "ObservationProductIdentityPayloadFields", "ObservationProductIdentityPayloadGroups",
    ],
    "TimelineDiffObservationEvents": [
        "ObservationLightingEvents", "ObservationPointingEvents", "ObservationPriorityEvents",
        "ObservationQualityEvents", "ObservationQualityEventPayload", "ObservationOutcomeEvents",
    ],
    "TimelineDiffLinkQuality": [
        "LinkQualityFields", "LinkQualityAssessment", "LinkQualityDataRateFields",
        "LinkQualityDataRateLookupFields", "LinkQualityTelemetryFields", "LinkQualityEvents",
    ],
    "TimelineDiffCollectionLatency": [
        "CollectionLatencyFields", "CollectionLatencyDeliveryFields", "CollectionLatencyDurationFields",
        "CollectionLatencyGapFields", "CollectionLatencyTimingFields", "CollectionLatencyEvents",
    ],
    "TimelineDiffResourceEvents": [
        "ResourceMarginFields", "ResourceMarginEvents", "ResourceAvailabilityEvents",
        "ResourceAvailabilityEvidence", "ResourcePressureEvents", "ResourceIdentityEvents",
        "StationThroughputFields", "StationThroughputAmountFields", "StationThroughputAmountLookupFields",
        "StationThroughputEvents",
    ],
    "TimelineDiffContactCommandIdentity": [
        "ContactCommandIdentityFields", "ContactCommandIdentityEvents", "ContactIdentityEventPayload",
        "CommandIdentityEvents", "CommandIdentityEventPayload",
    ],
}
GROUPS = {k: ["TimelineDiff" + m for m in v] for k, v in GROUPS.items()}
OWN = {}  # source short -> target short
for t, ms in GROUPS.items():
    for m in ms:
        OWN[m] = t

MODDOC = {
    "TimelineDiffFields": "Shared field readers for timeline-diff rows: first-present value lookups, activity identity, and status-transition fields.",
    "TimelineDiffObservationFields": "Observation lighting, pointing, attitude, priority and quality field readers for timeline-diff rows.",
    "TimelineDiffObservationIdentity": "Observation target and product identity fields, payloads and pressure events for timeline-diff rows.",
    "TimelineDiffObservationEvents": "Observation lighting, pointing, priority, quality and outcome pressure events for timeline-diff rows.",
    "TimelineDiffLinkQuality": "Link-quality fields, assessment and pressure events for timeline-diff rows.",
    "TimelineDiffCollectionLatency": "Collection-latency fields and pressure events for timeline-diff rows.",
    "TimelineDiffResourceEvents": "Resource margin, availability, identity and station-throughput pressure events for timeline-diff rows.",
    "TimelineDiffContactCommandIdentity": "Contact and command identity mismatch fields, payloads and pressure events for timeline-diff rows.",
}

def read(p): return open(p).read()
def short(path): return os.path.basename(path)[:-3]
def camel(snake): return "".join(w.capitalize() for w in snake.split("_"))

# ---- load
files = {}
for f in glob.glob(CP + "timeline_diff_*.ex"):
    s = read(f)
    m = re.search(r"defmodule " + NS + r"(\w+) do", s)
    files[m.group(1)] = (f, s)

# ---- parse units
BODY_START = re.compile(r"^  (def|defp|@|alias|import|require|use)\b")

def split_module(s):
    lines = s.split("\n")
    # strip defmodule line and final end
    start = next(i for i, l in enumerate(lines) if l.startswith("defmodule"))
    end = max(i for i, l in enumerate(lines) if l == "end")
    body = lines[start + 1:end]
    units, cur = [], []
    pending = []  # blank/comment lines
    for l in body:
        if BODY_START.match(l):
            if cur: units.append(cur)
            cur = pending + [l]; pending = []
        elif l.strip() == "" or l.strip().startswith("#"):
            if cur and l.strip() == "":
                pending.append(l)
            else:
                pending.append(l)
        else:
            cur += pending + [l]; pending = []
    if cur: units.append(cur)
    return units

def unit_kind(u):
    for l in u:
        if BODY_START.match(l):
            m = re.match(r"^  (def|defp)\s+(\w+[?!]?)", l)
            if m: return ("fun", m.group(2), arity(l), m.group(1))
            m = re.match(r"^  @(\w+)", l)
            if m and m.group(1) not in ("moduledoc", "doc", "spec"): return ("attr", m.group(1), 0, "")
            m = re.match(r"^  (alias|import|require|use)", l)
            if m: return ("dir", m.group(1), 0, "")
            return ("other", "", 0, "")
    return ("other", "", 0, "")

def arity(head):
    i = head.index("(") if "(" in head.split(" when ")[0].split(" do")[0].split(",\n")[0] else -1
    m = re.match(r"^  defp? \w+[?!]?", head)
    rest = head[m.end():]
    if not rest.startswith("("):
        return 0
    depth, n, seen, j = 0, 0, False, 0
    for j, c in enumerate(rest):
        if c in "([{": depth += 1
        elif c in ")]}":
            depth -= 1
            if depth == 0: break
        elif c == "," and depth == 1: n += 1
        elif depth >= 1 and not c.isspace(): seen = True
    return n + 1 if seen else 0

# multi-line heads: arity needs full head; recompute from joined unit text
def unit_arity(u):
    text = "\n".join(u)
    m = re.search(r"^  defp? (\w+[?!]?)", text, re.M)
    rest = text[m.end():]
    if not rest.startswith("("): return 0
    depth, n, seen = 0, 0, False
    for c in rest:
        if c in "([{<": depth += 1 if c != "<" else 0
        if c in ")]}":
            depth -= 1
            if depth == 0: break
        elif c == "," and depth == 1: n += 1
        elif depth >= 1 and c not in "([{ \n": seen = True
    return n + 1 if seen else 0

def fun_units(units):
    out = []
    for u in units:
        k = unit_kind(u)
        if k[0] == "fun":
            out.append((k[1], unit_arity(u), k[3], u))
    return out

# ---- step 1: facade removal (delegations with identical args)
DELEG = re.compile(r"^  defp? (\w+[?!]?)\(([^()]*)\)(?:,\s*\n?\s*do:\s*|\s+do\s*\n\s*)(\w+)\.(\w+[?!]?)\(\s*([^()]*?)\s*\)\s*(?:\n  end)?\s*$", re.S)
def norm_args(a): return re.sub(r"\s+", "", a)

deleg = {}  # (mod, fun, arity) -> (mod2, fun2)
for mod, (f, s) in files.items():
    for u in split_module(s):
        k = unit_kind(u)
        if k[0] != "fun": continue
        text = "\n".join(u).strip("\n").rstrip()
        text = re.sub(r"^(\s*(?:@doc[^\n]*\n)+)", "", text)
        m = DELEG.match(text)
        if m and norm_args(m.group(2)) == norm_args(m.group(5)) and re.fullmatch(r"[a-z_0-9,]*", norm_args(m.group(2))):
            deleg[(mod, m.group(1), unit_arity(u))] = (m.group(3), m.group(4))
print("delegations:", len(deleg), file=sys.stderr)

def resolve(mod, fun, ar):
    seen = 0
    while (mod, fun, ar) in deleg and seen < 20:
        mod, fun = deleg[(mod, fun, ar)]
        seen += 1
    return mod, fun

fn_rewrite = {}
for (mod, fun, ar) in deleg:
    fn_rewrite[(mod, fun)] = resolve(mod, fun, ar)

def local_deleg(text, mod):
    for (m, fun, ar), (m2, f2) in list(deleg.items()):
        if m != mod: continue
        t2, f3 = resolve(m, fun, ar)
        text = re.sub(r"(?<![\w.@&])" + re.escape(fun) + r"(?=\()", t2 + "." + f3, text)
        text = re.sub(r"&" + re.escape(fun) + r"/", "&" + t2 + "." + f3 + "/", text)
    return text

# module state: name -> units (excluding delegation defs)
state = {}
for mod, (f, s) in files.items():
    units = []
    for u in split_module(s):
        k = unit_kind(u)
        if k[0] == "fun" and (mod, k[1], unit_arity(u)) in deleg:
            continue
        units.append(u)
    state[mod] = units

def alias_names(units):
    names = []
    for u in units:
        if unit_kind(u)[:2] == ("dir", "alias"):
            t = " ".join(x.strip() for x in u).replace("alias ", "", 1)
            m = re.match(r"([\w.]+)\.\{(.*)\}", t)
            if m:
                for p in m.group(2).split(","):
                    if p.strip(): names.append(m.group(1) + "." + p.strip())
            else:
                names.append(t.strip())
    return names

def snake(s): return re.sub(r"(?<!^)([A-Z])", r"_\1", s).lower()

# ---- step 2: merge groups
report = []
newbody = {}
newaliases = {}
newdirs = {}
ref_map = {}   # (srcmod, fun) -> (target, newfun)   for every function defined in a src
all_defs = {}  # target -> {name: set(arity)}
for target, srcs in GROUPS.items():
    srcs = [x for x in srcs if x in state]
    aliases, dirs, attrs = set(), [], {}
    defined = {}  # (name, arity) -> (src, units)
    per = {}
    renames = {}
    for src in srcs:
        aliases.update(alias_names(state[src]))
        own = []
        for u in state[src]:
            k = unit_kind(u)
            if k[0] == "dir":
                if k[1] != "alias": dirs.append(u)
            elif k[0] == "attr":
                txt = "\n".join(u).strip()
                if k[1] in attrs:
                    if attrs[k[1]] != txt: report.append(f"ATTR COLLISION {target} @{k[1]} ({src})")
                else:
                    attrs[k[1]] = txt; own.append(u)
            elif k[0] == "fun":
                own.append(u)
            elif "\n".join(u).strip() and not any(l.startswith("  @moduledoc") for l in u):
                own.append(u)
        per[src] = own
    for src in srcs:
        groups = {}
        for u in per[src]:
            k = unit_kind(u)
            if k[0] == "fun": groups.setdefault((k[1], unit_arity(u)), []).append(u)
        for key, us in groups.items():
            if key in defined and defined[key][0] != src:
                a = "\n".join("\n".join(u) for u in defined[key][1]).replace("defp ", "def ")
                b = "\n".join("\n".join(u) for u in us).replace("defp ", "def ")
                if a == b:
                    per[src] = [u for u in per[src] if not (unit_kind(u)[0] == "fun" and (unit_kind(u)[1], unit_arity(u)) == key)]
                    report.append(f"DEDUPE {target}: {src}.{key[0]}/{key[1]}")
                else:
                    prefix = snake(src.replace("TimelineDiff", "", 1))
                    renames.setdefault(src, {})[key[0]] = prefix + "_" + key[0]
                    report.append(f"RENAME {target}: {src}.{key[0]}/{key[1]} -> {prefix}_{key[0]}")
            else:
                defined[key] = (src, us)
    body_parts = []
    for src in srcs:
        rn = renames.get(src, {})
        for u in per[src]:
            t = local_deleg("\n".join(u), src)
            for fun, new in rn.items():
                t = re.sub(r"(?<![\w.@])" + re.escape(fun) + r"(?=\()", new, t)
                t = re.sub(r"&" + re.escape(fun) + r"/", "&" + new + "/", t)
            body_parts.append(t)
        for u in per[src]:
            k = unit_kind(u)
            if k[0] == "fun":
                ref_map[(src, k[1])] = (target, rn.get(k[1], k[1]))
    # also functions dropped as dedupe still resolve to target
    for (name, ar), (src0, us) in defined.items():
        for src in srcs:
            ref_map.setdefault((src, name), (target, name))
    newbody[target] = "\n".join(body_parts)
    newaliases[target] = aliases
    newdirs[target] = dirs
    all_defs[target] = defined

print("\n".join(report), file=sys.stderr)

# ---- step 3: rewrite references
def rewrite_text(text, current=None):
    # delegation facades first
    for (m1, f1), (m2, f2) in fn_rewrite.items():
        text = re.sub(r"(?<![\w.])" + m1 + r"\." + re.escape(f1) + r"(?![\w?!])", m2 + "." + f2, text)
    # then merged modules: Src.fun -> Target.fun / local
    def rep(m):
        src, fun = m.group(1), m.group(2)
        tgt, new = ref_map.get((src, fun), (OWN[src], fun))
        return (new if tgt == current else tgt + "." + new)
    return re.sub(r"(?<![\w.])(" + "|".join(OWN) + r")\.([a-z_]\w*[?!]?)", rep, text)

# external references decide visibility
ext_refs = {t: set() for t in GROUPS}
def scan_ext(text, current):
    for m in re.finditer(r"(?<![\w.])(" + "|".join(GROUPS) + r")\.([a-z_]\w*[?!]?)", text):
        if m.group(1) != current: ext_refs[m.group(1)].add(m.group(2))

all_paths = []
for root in ROOTS:
    for dp, _, fs in os.walk(root):
        for fn in fs:
            if fn.endswith((".ex", ".exs")): all_paths.append(os.path.join(dp, fn))
src_files = {files[n][0] for n in OWN if n in files}
out_files = {}
for p in all_paths:
    if p in src_files: continue
    t = read(p)
    if "TimelineDiff" not in t: continue
    mm = re.search(r"defmodule \S+\.(\w+) do", t)
    if mm and mm.group(1) in state and any(k[0] == mm.group(1) for k in deleg):
        t = "defmodule " + NS + mm.group(1) + " do\n" + "\n".join("\n".join(u) for u in state[mm.group(1)]) + "\nend\n"
    n = rewrite_text(local_deleg(t, mm.group(1)) if mm else t)
    scan_ext(n, None)
    if n != t: out_files[p] = n
# references from other (non-merged) timeline_diff modules are in out_files already (they are in all_paths)

# cross-group references between merged modules
for target in GROUPS:
    body = rewrite_text(newbody[target], current=target)
    newbody[target] = body
    scan_ext(body, target)

def fix_visibility(target, body):
    keep = ext_refs[target]
    units = split_module("defmodule X do\n" + body + "\nend\n")
    out = []
    for u in units:
        k = unit_kind(u)
        if k[0] == "fun":
            t = "\n".join(u)
            if k[1] in keep:
                t = re.sub(r"^  defp ", "  def ", t, flags=re.M)
            else:
                t = re.sub(r"^  def ", "  defp ", t, flags=re.M)
            out.append(t)
        else:
            out.append("\n".join(u))
    return "\n".join(out)

for target in GROUPS:
    body = fix_visibility(target, newbody[target])
    keepal = sorted(a for a in newaliases[target])
    alias_txt = "\n".join("  alias " + a for a in keepal)
    dirs = "\n".join("\n".join(u) for u in newdirs[target])
    doc = MODDOC[target]
    header = f'  @moduledoc """\n  {doc}\n  """\n\n' + (alias_txt + "\n\n" if alias_txt else "") + (dirs + "\n\n" if dirs else "")
    text = f"defmodule {NS}{target} do\n{header}{body.strip(chr(10))}\nend\n"
    out_files[CP + snake(target) + ".ex"] = text

for p, t in out_files.items():
    open(p, "w").write(t)
for name in OWN:
    f = files[name][0] if name in files else None
    if f and os.path.exists(f) and f not in out_files:
        os.remove(f)
# facade modules that were not merged and are now fully empty are left for manual review
print("wrote", len(out_files), file=sys.stderr)
