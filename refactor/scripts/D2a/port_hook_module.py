#!/usr/bin/env python3
"""Port a moved collect hook module off CandidateRefresh.SourceReports.Collection.

Usage: port_hook_module.py FILE OLD_MODULE NEW_MODULE
Rewrites the module name and the Collection helpers it used onto Orbital.Artifact.Encoding and
Orbital.Lineage.Aggregate (idempotent)."""
import re, sys

path, old, new = sys.argv[1:4]
s = open(path).read()
s = s.replace(old, new)
s = re.sub(r"\n  import OrbitalDynamics\.CandidateRefresh\.SourceReports\.Collection,\n    only: \[[^\]]*\]\n", "\n", s)
s = re.sub(r"\n  import OrbitalDynamics\.CandidateRefresh\.SourceReports\.Collection, only: \[[^\]]*\]\n", "\n", s)
s = s.replace("  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection\n", "")
s = re.sub(r"Collection\.encode\(([^()]*?), :(?:lists|maps|string_keys)\)", r"Encoding.encode_value(\1)", s)
s = re.sub(r"\bfield\((\w+), :(\w+)\)", r'\1["\2"]', s)
s = re.sub(r"\bfield\((\w+), (\w+)\)", r"Map.get(\1, \2)", s)
s = re.sub(r"(?<![\w.])normalized_token\(", "Aggregate.token(", s)
s = s.replace("&normalized_token/1", "&Aggregate.token/1")
s = re.sub(r"(?<![\w.])maybe_put\(", "Encoding.maybe_put(", s)
s = s.replace("|> maybe_put(", "|> Encoding.maybe_put(")
s = re.sub(r"Collection\.count_values\(([^,]+), (\"[^\"]+\")\)", r"Aggregate.frequencies(Enum.map(\1, &Map.get(&1, \2)))", s)
s = re.sub(r"Collection\.count_tokens\(([^,]+), (\"[^\"]+\")\)", r"Aggregate.token_frequencies(Enum.map(\1, &Map.get(&1, \2)))", s)
aliases = []
if "Encoding." in s and "alias Orbital.Artifact.Encoding" not in s:
    aliases.append("  alias Orbital.Artifact.Encoding\n")
if "Aggregate." in s and "alias Orbital.Lineage.Aggregate" not in s:
    aliases.append("  alias Orbital.Lineage.Aggregate\n")
if aliases:
    s = re.sub(r"(  @moduledoc (?:false|\"\"\".*?\"\"\")\n)", lambda m: m.group(1) + "\n" + "".join(aliases), s, count=1, flags=re.S)
open(path, "w").write(s)
