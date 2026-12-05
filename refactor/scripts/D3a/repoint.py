#!/usr/bin/env python3
"""Repoint references of a deleted CampaignPlanner module to its replacement.

usage: repoint.py OldShortName New.Full.Module Alias [more pairs...]
Removes `OldShortName` from `alias OrbitalDynamics.CampaignPlanner.{...}` groups, adds
`alias New.Full.Module, as: Alias` after the aliases of the file, and renames uses.
"""
import re, sys, pathlib

root = pathlib.Path(__file__).resolve().parents[3] / "packages"
args = sys.argv[1:]
pairs = [(args[i], args[i + 1], args[i + 2]) for i in range(0, len(args), 3)]
CP = "OrbitalDynamics.CampaignPlanner"

for path in list(root.glob("*/lib/**/*.ex")) + list(root.glob("*/test/**/*.ex*")):
    text = path.read_text()
    orig = text
    for old, new, alias in pairs:
        full_old = f"{CP}.{old}"
        if old not in text:
            continue
        # fully qualified uses
        text = re.sub(rf"\b{re.escape(full_old)}\b", alias if f"as: {alias}" in text else new, text)
        grouped = re.search(r"alias OrbitalDynamics\.CampaignPlanner\.\{([^}]*)\}", text)
        used_bare = re.search(rf"(?<![\w.]){old}\b", text)
        if not used_bare:
            continue
        # drop from group aliases
        def drop(m):
            names = [n.strip() for n in m.group(1).split(",") if n.strip()]
            names = [n for n in names if n != old]
            if not names:
                return ""
            if len(names) == 1:
                return f"alias {CP}.{names[0]}"
            return "alias OrbitalDynamics.CampaignPlanner.{" + ", ".join(names) + "}"
        text = re.sub(r"alias OrbitalDynamics\.CampaignPlanner\.\{([^}]*)\}", drop, text, flags=re.S)
        text = re.sub(rf"alias {re.escape(full_old)}(, as: \w+)?\n", "", text)
        text = re.sub(rf"(?<![\w.]){old}\b", alias, text)
        line = f"  alias {new}, as: {alias}\n"
        if line not in text:
            m = list(re.finditer(r"^  alias [^\n]*[^,\n]\n(?!    as:)", text, flags=re.M))
            m = [x for x in m if True]
            if m:
                pos = m[-1].end()
                text = text[:pos] + line + text[pos:]
            else:
                text = re.sub(r"(defmodule .* do\n)(  @moduledoc.*?\n  \"\"\"\n|  @moduledoc false\n)?", lambda mm: mm.group(0) + "\n" + line, text, count=1, flags=re.S)
    if text != orig:
        path.write_text(text)
        print("updated", path.relative_to(root))
