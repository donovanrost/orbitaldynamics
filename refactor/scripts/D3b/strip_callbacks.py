"""D3b step 1: replace callback injection in timeline_diff_* with direct calls.

Reads the callback table from timeline_diff_pressure_event_callbacks.ex (must still exist),
rewrites `callback!(callbacks, :key).(args)` to `Mod.fun(args)`, removes `callbacks` params
and default_callbacks helpers.  Run from the worktree root.
"""
import glob, re, sys

D = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/"
NS = "OrbitalDynamics.CampaignPlanner."
src = open(D + "timeline_diff_pressure_event_callbacks.ex").read()
table = {}
for m in re.finditer(r"(\w+\??):\s*&(\w+)\.(\w+\??)/(\d)", src):
    table[m.group(1)] = (m.group(2), m.group(3))
# multi-line entries (key:\n &Mod.fun/n)
for m in re.finditer(r"(\w+\??):\s*\n\s*&(\w+)\.(\w+\??)/(\d)", src):
    table[m.group(1)] = (m.group(2), m.group(3))

ENC = {"compact_map", "stringify_keys", "encode_value"}
files = [f for f in glob.glob(D + "timeline_diff_*.ex") if not f.endswith("pressure_event_callbacks.ex")]
for f in files:
    s = open(f).read()
    used = set()
    selfmod = re.search(r"defmodule " + NS + r"(\w+) do", s).group(1)
    local = {}
    blk = re.search(r"\n  defp default_callbacks do\n(.*?)\n  end\n", s, flags=re.S)
    if blk:
        b = blk.group(1)
        for m in re.finditer(r"(\w+\??):\s*&(?:(\w+)\.)?(\w+\??)/(\d)", b):
            local[m.group(1)] = (m.group(2), m.group(3))
        for m in re.finditer(r"(\w+\??):\s*fn\s*->\s*(@\w+)\s*end", b):
            local[m.group(1)] = ("@", m.group(2))
        for k, v in local.items():
            if k in table and table[k] != v:
                print("CONFLICT", f.split("/")[-1], k, table[k], v)
    def repl(m):
        key = m.group(1)
        mod, fun = local.get(key) or table[key]
        if mod == "@":
            return fun
        if mod is None or mod == selfmod:
            return fun + "("
        if mod == "ValueEncoding" and fun in ENC:
            mod = "Orbital.Artifact.Encoding"
        used.add(mod)
        return f"{mod}.{fun}("
    def repl0(m):
        r = repl(m)
        return r if r.startswith("@") else r + ")"
    s = re.sub(r"callback!\(callbacks, :(\w+\??)\)\.\(\)", repl0, s)
    s = re.sub(r"callback!\(callbacks, :(\w+\??)\)\.\(\s*", lambda m: repl(m), s)
    s = re.sub(r"\n\s*defp callback!\(callbacks, key\), do: Keyword\.fetch!\(callbacks, key\)\n", "\n", s)
    # default_callbacks definition
    s = re.sub(r"\n  defp default_callbacks do\n.*?\n  end\n", "\n", s, flags=re.S)
    # arity forwarders: def f(a), do: f(a, default_callbacks())
    s = re.sub(r"\n  def (\w+\??)\([^\n]*\),\s*\n?\s*do:\s*\1\([^\n]*default_callbacks\(\)\)[ \t]*\n", "\n", s)
    s = re.sub(r",\s*default_callbacks\(\)", "", s)
    # strip callbacks params
    s = re.sub(r",\s*callbacks(?=\s*[,)])", "", s)
    s = re.sub(r"\(\s*callbacks\s*,\s*", "(", s)
    s = re.sub(r"\(callbacks\)", "()", s)
    # aliases
    mods = {u for u in used if "." not in u}
    if mods:
        existing = "\n".join(l for l in s.split("\n") if l.lstrip().startswith("alias "))
        need = sorted(u for u in mods if not re.search(r"\b" + u + r"\b", existing))
        if need:
            add = "\n".join(f"  alias {NS}{u}" for u in need)
            s = s.replace("@moduledoc false\n", "@moduledoc false\n\n" + add + "\n", 1)
    if "Orbital.Artifact.Encoding" in used and "alias Orbital.Artifact.Encoding" not in s:
        s = s.replace("Orbital.Artifact.Encoding.", "Encoding.")
        s = s.replace("@moduledoc false\n", "@moduledoc false\n\n  alias Orbital.Artifact.Encoding\n", 1)
    open(f, "w").write(s)
print(len(files), "files")
