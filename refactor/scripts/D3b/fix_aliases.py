"""D3b step 3: recompute aliases in files that reference timeline_diff modules."""
import os, re

CP = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/"
NS = "OrbitalDynamics.CampaignPlanner"
known = {os.path.basename(f)[:-3] for f in os.listdir(CP) if f.startswith("timeline_diff_")}
mods = set()
for f in os.listdir(CP):
    if f.startswith("timeline_diff_"):
        m = re.search(r"defmodule \S+\.(\w+) do", open(CP + f).read())
        mods.add(m.group(1))

ALIAS = re.compile(r"^  alias ([\w.]+)(?:\.\{([^}]*)\})?[ \t]*\n", re.M)
paths = []
for root in ["packages/orbital_dynamics/lib"]:
    for dp, _, fs in os.walk(root):
        for fn in fs:
            if fn.endswith(".ex"): paths.append(os.path.join(dp, fn))
for p in paths:
    s = open(p).read()
    if "TimelineDiff" not in s and "timeline_diff" not in p: continue
    if "alias" not in s and "TimelineDiff" not in s: continue
    stmts = list(ALIAS.finditer(s))
    own = re.search(r"defmodule (\S+) do", s).group(1)
    names, first = [], None
    for m in stmts:
        if re.match(r"^\s+alias [\w.]+(?:\.\{[^}]*\})?\s*,\s*as:", s[m.start():m.end() + 30]): continue
        # skip "as:" forms (they have trailing ", as:" and don't match ALIAS fully anyway)
        full = m.group(1)
        if m.group(2) is not None:
            for part in m.group(2).split(","):
                if part.strip(): names.append(full + "." + part.strip())
        else:
            names.append(full)
        if first is None: first = m.start()
    body = ALIAS.sub("", s)
    # drop leftover continuation of brace forms is handled by regex (multi-line [^}] spans newlines)
    keep = set()
    for n in names:
        short = n.split(".")[-1]
        if re.search(r"(?<![\w.])" + short + r"\b", body):
            keep.add(n)
    for short in mods:
        full = NS + "." + short
        if full != own and re.search(r"(?<![\w.])" + short + r"\.", body) and full not in keep:
            keep.add(full)
    if set(names) == keep and not first:
        continue
    if not keep and first is None: continue
    grouped = {}
    for n in sorted(keep):
        ns, short = n.rsplit(".", 1)
        grouped.setdefault(ns, []).append(short)
    lines = []
    for ns in sorted(grouped):
        sh = grouped[ns]
        lines.append(f"  alias {ns}.{sh[0]}" if len(sh) == 1 else f"  alias {ns}.{{{', '.join(sh)}}}")
    new = "\n".join(lines) + ("\n" if lines else "")
    if first is None:
        idx = s.index("@moduledoc")
        end = s.index("\n", idx)
        # skip heredoc
        if s[idx:].startswith('@moduledoc """'):
            end = s.index('"""', idx + 14) + 3
        s2 = s[:end] + "\n\n" + new + s[end:]
    else:
        s2 = s[:first] + new + ALIAS.sub("", s[first:], count=0)
        # earlier stmts before `first` do not exist by definition
    if s2 != s:
        open(p, "w").write(s2)
