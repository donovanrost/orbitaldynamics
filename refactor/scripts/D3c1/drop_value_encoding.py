#!/usr/bin/env python3
"""Repoint CampaignPlanner.ValueEncoding calls to Orbital.Artifact.Encoding / Branch / RowFields
and drop the alias. usage: drop_value_encoding.py FILE..."""
import re, sys
MAP = {
    "stringify_keys": "Encoding.stringify_keys",
    "encode_value": "Encoding.encode_value",
    "compact_map": "Encoding.compact_map",
    "branch_id_fragment": "Branch.fragment",
    "reject_empty_values": "RowFields.reject_empty_values",
    "put_default_if_present": "RowFields.put_default_if_present",
    "get_key": "RowFields.get_key",
}
for p in sys.argv[1:]:
    t = open(p).read()
    if "ValueEncoding" not in t:
        continue
    if re.search(r"alias OrbitalDynamics\.(CandidateRefresh|OperatorReview)\.ValueEncoding", t):
        print("skip (other ValueEncoding):", p); continue
    unknown = set(re.findall(r"ValueEncoding\.(\w+)", t)) - set(MAP)
    if unknown:
        print("UNKNOWN", p, unknown); continue
    used = set()
    def rep(m):
        used.add(MAP[m.group(1)].split(".")[0]); return MAP[m.group(1)]
    t = re.sub(r"(?<![\w.])(?:OrbitalDynamics\.CampaignPlanner\.)?ValueEncoding\.(\w+)", rep, t)
    # captures like &ValueEncoding.x/1 are covered by the same regex
    # drop alias
    t = re.sub(r"  alias OrbitalDynamics\.CampaignPlanner\.ValueEncoding\n", "", t)
    def grp(m):
        names = [n.strip() for n in m.group(1).split(",") if n.strip()]
        names = [n for n in names if n != "ValueEncoding"]
        if len(names) == len(m.group(1).split(",")) :
            return m.group(0)
        if not names: return ""
        if len(names) == 1: return "  alias OrbitalDynamics.CampaignPlanner.%s\n" % names[0]
        one = "  alias OrbitalDynamics.CampaignPlanner.{%s}\n" % ", ".join(names)
        if len(one) <= 100: return one
        return "  alias OrbitalDynamics.CampaignPlanner.{\n" + ",\n".join("    " + n for n in names) + "\n  }\n"
    t = re.sub(r"  alias OrbitalDynamics\.CampaignPlanner\.\{([^}]*)\}\n", grp, t)
    add = []
    if "Encoding" in used and "alias Orbital.Artifact.Encoding" not in t: add.append("  alias Orbital.Artifact.Encoding\n")
    if "Branch" in used and "alias Orbital.Lineage.Branch" not in t: add.append("  alias Orbital.Lineage.Branch\n")
    if "RowFields" in used and not re.search(r"alias OrbitalDynamics\.CampaignPlanner\.RowFields|\n    RowFields", t) :
        add.append("  alias OrbitalDynamics.CampaignPlanner.RowFields\n")
    if add:
        t = re.sub(r"(defmodule [\w.]+ do\n(?:  @moduledoc (?:false|\"\"\".*?\"\"\"|\"[^\n]*\")\n))", lambda m: m.group(1) + "\n" + "".join(add), t, count=1, flags=re.S)
    open(p, "w").write(t)
    print("ok", p)
