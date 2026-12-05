"""A2: replace private canonical-encoding helpers in packages/orbital_planning with
OrbitalDynamics.Artifact.Encoding.  Usage: python3 -I replace_helpers.py <repo-root> [--dry]

Classification is by normalised clause text (see parse.norm); delegating wrappers
(`def f(x), do: Mod.f(x)`) resolve through the target module's classification.
Replay is idempotent: already-replaced files have no matching groups.
"""
import glob, hashlib, os, re, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parse import clauses, norm, NAMES

ROOT = sys.argv[1]
DRY = "--dry" in sys.argv
ENC = "OrbitalDynamics.Artifact.Encoding"

CLASS = {  # fingerprint (md5[:6] of " ## " joined normalised clauses) -> Encoding function
    "baa7ab": "compact_map", "1ea900": "compact_map", "aabda3": "encode_key",
    "b18901": "key_string", "be2871": "key_string", "b3e694": "identity_text",
    "b976c2": "encode_scalar", "59ecb4": "encode_scalar", "881b9d": "encode_value",
    "4616da": "encode_scalar", "23bb15": "encode_scalar", "5d4dd3": "first_number",
    "37df19": "first_number", "860264": "first_number_in", "7df16d": "maybe_put",
    "7a14bd": "maybe_put_present", "1390df": "maybe_put", "f6e0bf": "numeric_or_nil",
    "f33c74": "numeric_or_nil", "3c4499": "numeric_value", "b747ac": "numeric_value",
    "e44933": "numeric_or_nil", "59640e": "numeric_or_nil", "87dcff": "numeric_value",
    "5e6c1a": "stable_id?", "9ccbfd": "stable_id_string?", "b0bd54": "stable_id_string?",
    "8787c2": "stable_id_string?", "2bd039": "stable_id_string?", "a38cf4": "stable_id_or_nil",
    "1a65a9": "stable_id_or_nil", "4c06bf": "stringify_keys", "342ccf": "stringify_keys",
    "0be9a5": "stringify_keys", "89f619": "stringify_keys", "3ce57d": "stringify_keys",
    "166374": "stringify_keys", "2bd3cc": "stringify_keys",
}
DELEGATE = re.compile(r"^\s*defp? (\w+[?!]?)\((\w+)\),?\s*(?:do:)?\s*([\w.]+)\.(\w+[?!]?)\(\2\)\s*$", re.S)

files = [f for f in glob.glob(ROOT + "/packages/orbital_planning/lib/**/*.ex", recursive=True)]
src = {f: open(f).read() for f in files}
info = {}      # file -> {(name, arity): [clauses]}
modfile = {}   # module -> file
aliases = {}   # file -> {Short: Full}
for f, t in src.items():
    by = collections.defaultdict(list)
    for c in clauses(t):
        if c["name"] in NAMES:
            by[(c["name"], c["arity"])].append(c)
    info[f] = by
    for m in re.finditer(r"^defmodule ([\w.]+) do", t, re.M):
        modfile[m.group(1)] = f
    a = {}
    for m in re.finditer(r"^\s*alias ([\w.]+)\.\{([^}]*)\}", t, re.M):
        for part in m.group(2).split(","):
            part = part.strip()
            if part:
                a[part.split(".")[-1]] = m.group(1) + "." + part
    for m in re.finditer(r"^\s*alias ([\w.]+)(?:, as: (\w+))?\s*$", t, re.M):
        a[m.group(2) or m.group(1).split(".")[-1]] = m.group(1)
    aliases[f] = a


def resolve_mod(f, short):
    if short in aliases[f]:
        return aliases[f][short]
    return short


def group_fp(cs):
    return hashlib.md5(" ## ".join(norm(c["text"]) for c in cs).encode()).hexdigest()[:6]


def classify(f, key, seen=()):
    cs = info[f].get(key)
    if not cs:
        return None
    fp = group_fp(cs)
    if fp in CLASS:
        return CLASS[fp]
    if len(cs) == 1:
        m = DELEGATE.match(cs[0]["text"])
        if m and m.group(1) == key[0] and (f, key) not in seen:
            mod = resolve_mod(f, m.group(3))
            tf = modfile.get(mod)
            if tf and tf != f:
                return classify(tf, (m.group(4), key[1]), seen + ((f, key),))
    return None


removed = {}        # file -> {(name, arity): enc_fn}
public = {}         # (module, name, arity) -> enc_fn
unmatched = collections.defaultdict(list)
for f in files:
    mods = re.findall(r"^defmodule ([\w.]+) do", src[f], re.M)
    for key, cs in info[f].items():
        fn = classify(f, key)
        if fn:
            removed.setdefault(f, {})[key] = fn
            if any(c["kind"] == "def" for c in cs):
                for mname in mods[:1]:
                    public[(mname, key[0], key[1])] = fn
        else:
            unmatched[key].append(f)

# ---- call-site rewriting -------------------------------------------------------
def count_args(s, open_idx):
    depth = 0; n = 0; seen = False
    for i in range(open_idx, len(s)):
        ch = s[i]
        if ch in "([{": depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth == 0: return (n + 1 if seen else 0), i
        elif ch == "," and depth == 1: n += 1
        elif depth >= 1 and not ch.isspace(): seen = True
    return None, None


def rewrite_calls(text, local, qualified, f):
    """local: {(name, arity): fn}; qualified: {(ModShort|Full, name, arity): fn}"""
    out = []; i = 0; changed = False
    names = {n for n, _ in local} | {n for _, n, _ in qualified}
    pat = re.compile(r"(?<![\w.:?!])((?:[A-Z]\w*\.)*)([a-z_]\w*[?!]?)\(|&((?:[A-Z]\w*\.)*)([a-z_]\w*[?!]?)/(\d+)")
    pos = 0
    for m in pat.finditer(text):
        if m.group(2):
            qual, name = m.group(1), m.group(2)
            if name not in names: continue
            # skip definitions
            line_start = text.rfind("\n", 0, m.start()) + 1
            if re.match(r"\s*(defp?|defmacrop?|@spec|@callback)\s*$", text[line_start:m.start()]): continue
            n, close = count_args(text, m.end() - 1)
            if n is None: continue
            if re.search(r"\|>\s*$", text[:m.start()]): n += 1
            fn = None
            if qual:
                full = resolve_mod(f, qual[:-1])
                fn = qualified.get((full, name, n))
            else:
                fn = local.get((name, n))
            if fn:
                out.append(text[pos:m.start()]); out.append("Encoding." + fn + "("); pos = m.end(); changed = True
        else:
            qual, name, n = m.group(3), m.group(4), int(m.group(5))
            if name not in names: continue
            fn = qualified.get((resolve_mod(f, qual[:-1]), name, n)) if qual else local.get((name, n))
            if fn:
                out.append(text[pos:m.start()]); out.append("&Encoding." + fn + "/" + str(n)); pos = m.end(); changed = True
    out.append(text[pos:])
    return "".join(out), changed


def remove_groups(text, cs_list):
    L = text.split("\n")
    drop = set()
    for c in cs_list:
        a, b = c["start"], c["end"]
        while a > 0 and re.match(r"\s*(@doc false|@spec .*|@impl .*)$", L[a - 1]) and not L[a-1].strip().startswith("@impl"):
            a -= 1
        for k in range(a, b): drop.add(k)
        if b < len(L) and L[b].strip() == "": drop.add(b)
    return "\n".join(l for k, l in enumerate(L) if k not in drop)


def add_alias(text):
    if re.search(r"^\s*alias OrbitalDynamics\.Artifact\.Encoding\s*$", text, re.M): return text
    m = re.search(r"^(  )alias ", text, re.M)
    if m:
        return text[:m.start()] + f"  alias {ENC}\n" + text[m.start():]
    # no alias: insert after moduledoc (or defmodule line)
    m = re.search(r'^  @moduledoc (?:false|""".*?""")\n', text, re.M | re.S)
    if m:
        return text[:m.end()] + f"\n  alias {ENC}\n" + text[m.end():]
    m = re.search(r"^defmodule [\w.]+ do\n", text, re.M)
    return text[:m.end()] + f"  alias {ENC}\n\n" + text[m.end():]


qual_all = {(m, n, a): fn for (m, n, a), fn in public.items()}
changed_files = []
for f in files:
    local = removed.get(f, {})
    t = src[f]
    # rewrite is in-line, so line numbers of the clauses stay valid for removal
    t2, ch = rewrite_calls(t, local, qual_all, f)
    if local:
        cs_list = [c for key in local for c in info[f][key]]
        t2 = remove_groups(t2, cs_list)
    if t2 != t:
        t2 = add_alias(t2) if "Encoding." in t2 else t2
        changed_files.append(f)
        if not DRY: open(f, "w").write(t2)

# other packages: qualified calls to removed public functions
other = [f for p in ("orbital_planning/test", "orbital_dynamics/lib", "orbital_dynamics/test",
                     "orbital_core/lib", "orbital_core/test")
         for f in glob.glob(f"{ROOT}/packages/{p}/**/*.ex*", recursive=True)]
other += glob.glob(f"{ROOT}/apps/**/*.ex*", recursive=True)
for f in other:
    if "/_build/" in f or "/deps/" in f: continue
    t = open(f).read()
    aliases[f] = {}
    for m in re.finditer(r"^\s*alias ([\w.]+)\.\{([^}]*)\}", t, re.M):
        for part in m.group(2).split(","):
            part = part.strip()
            if part: aliases[f][part.split(".")[-1]] = m.group(1) + "." + part
    for m in re.finditer(r"^\s*alias ([\w.]+)(?:, as: (\w+))?\s*$", t, re.M):
        aliases[f][m.group(2) or m.group(1).split(".")[-1]] = m.group(1)
    t2, ch = rewrite_calls(t, {}, qual_all, f)
    if ch:
        t2 = add_alias(t2)
        changed_files.append(f)
        if not DRY: open(f, "w").write(t2)

print("changed files:", len(changed_files))
print("removed groups:", sum(len(v) for v in removed.values()))
print("UNMATCHED:")
for k, fs in sorted(unmatched.items()):
    print("  ", k, len(fs), fs[0].split("/lib/")[-1])
