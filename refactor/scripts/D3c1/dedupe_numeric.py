#!/usr/bin/env python3
"""Delete private numeric_or_nil copies (standard or ScalarValues wrapper) and call ScalarValues."""
import re, sys
STD = ("  defp numeric_or_nil(nil), do: nil\n  defp numeric_or_nil(value) when is_integer(value) or is_float(value), do: value\n\n"
       "  defp numeric_or_nil(value) when is_binary(value) do\n    case Float.parse(value) do\n      {number, \"\"} -> number\n      _error -> nil\n    end\n  end\n\n  defp numeric_or_nil(_value), do: nil\n")
WRAP = "  defp numeric_or_nil(value) do\n    ScalarValues.numeric_or_nil(value)\n  end\n"
for p in sys.argv[1:]:
    t = open(p).read()
    n = t
    n = n.replace(STD, "").replace(WRAP, "")
    if "defp numeric_or_nil" in n or n == t:
        if "defp numeric_or_nil" in n: print("left", p)
        if n == t: continue
    if "defp numeric_or_nil" in n:
        continue
    n = re.sub(r"(?<![\w.:])numeric_or_nil\(", "ScalarValues.numeric_or_nil(", n)
    n = n.replace("&numeric_or_nil/1", "&ScalarValues.numeric_or_nil/1")
    n = re.sub(r"\n{3,}", "\n\n", n)
    if not re.search(r"alias OrbitalDynamics\.CampaignPlanner\.ScalarValues|^    ScalarValues,?$|CampaignPlanner\.\{[^}]*ScalarValues", n, re.M):
        n = re.sub(r"(defmodule [\w.]+ do\n(?:  @moduledoc (?:false|\"\"\".*?\"\"\"|\"[^\n]*\")\n))", lambda m: m.group(1) + "\n  alias OrbitalDynamics.CampaignPlanner.ScalarValues\n", n, count=1, flags=re.S)
    open(p, "w").write(n); print("ok", p)
