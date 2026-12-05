#!/usr/bin/env python3
"""Delete private copies of encode_value/stringify_keys/compact_map and call Orbital.Artifact.Encoding.
usage: dedupe_helpers.py FILE..."""
import re, sys
NAMES = ("encode_value", "stringify_keys", "compact_map")

def clause_extent(t, s):
    le = t.index("\n", s)
    line = t[s:le]
    if re.search(r"\bdo\s*$", line):
        e = t.index("\n  end\n", s) + 7
        return e
    # `when` continuation heads or do: continuation
    e = le + 1
    while True:
        nl = t.find("\n", e)
        if nl == -1: break
        nxt = t[e:nl]
        if nxt.startswith("    ") and nxt.strip():
            e = nl + 1
        else:
            break
    return e

for p in sys.argv[1:]:
    t = open(p).read()
    changed = False
    for name in NAMES:
        pat = re.compile(r"^  defp %s\(" % name, re.M)
        if not pat.search(t):
            continue
        while True:
            m = pat.search(t)
            if not m: break
            e = clause_extent(t, m.start())
            t = t[:m.start()] + t[e:]
            changed = True
        t = re.sub(r"(?<![\w.:])%s\(" % name, "Encoding.%s(" % name, t)
        t = re.sub(r"&%s/1" % name, "&Encoding.%s/1" % name, t)
    if not changed: continue
    t = re.sub(r"\n{3,}", "\n\n", t)
    if "alias Orbital.Artifact.Encoding" not in t and not re.search(r"alias Orbital\.Artifact\.\{[^}]*Encoding", t):
        t = re.sub(r"(defmodule [\w.]+ do\n(?:  @moduledoc (?:false|\"\"\".*?\"\"\"|\"[^\n]*\")\n))", lambda m: m.group(1) + "\n  alias Orbital.Artifact.Encoding\n", t, count=1, flags=re.S)
    open(p, "w").write(t)
    print("ok", p)
