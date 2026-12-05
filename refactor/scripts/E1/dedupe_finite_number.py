#!/usr/bin/env python3 -I
"""E1 step 1: replace private finite_number?/1 copies in orbital_core with Arguments helpers."""
import re, glob, sys

SAFE = re.compile(
    r"  defp finite_number\?\(value\) when is_integer\(value\), do: abs\(value\) <= @safe_number_limit\n\n"
    r"  defp finite_number\?\(value\) when is_float\(value\) do\n"
    r"    value == value and value - value == 0\.0 and abs\(value\) <= @safe_number_limit\n  end\n\n"
    r"  defp finite_number\?\(_value\), do: false\n\n?")
FLOAT = re.compile(
    r"  defp finite_number\?\(value\) when is_integer\(value\), do: true\n\n"
    r"  defp finite_number\?\(value\) when is_float\(value\),\n"
    r"    do: value == value and value <= @max_float and value >= -@max_float\n\n"
    r"  defp finite_number\?\(_value\), do: false\n\n?")

for f in sorted(glob.glob("packages/orbital_core/lib/**/*.ex", recursive=True)):
    if f.endswith("/arguments.ex"):
        continue
    s = open(f).read()
    o = s
    new = None
    if SAFE.search(s):
        s = SAFE.sub("", s); new = "finite_number?"
    elif FLOAT.search(s):
        s = FLOAT.sub("", s); new = "representable_number?"
    if new is None:
        continue
    s = re.sub(r"(?<![\w.])finite_number\?\(", "Arguments.%s(" % new, s)
    s = s.replace("&finite_number?/1", "&Arguments.%s/1" % new)
    if "@safe_number_limit" in o and s.count("@safe_number_limit") == 1:
        s = re.sub(r"\n  @safe_number_limit [^\n]*\n", "\n", s)
    if "@max_float" in o and s.count("@max_float") == 1:
        s = re.sub(r"\n  @max_float [^\n]*\n", "\n", s)
    if not re.search(r"alias OrbitalDynamics\.(\{[^}]*\bArguments\b[^}]*\}|Arguments\b)", s) and "defmodule OrbitalDynamics.Arguments" not in s:
        # insert alias after moduledoc/first alias block
        m = re.search(r"^  alias [^\n]*\n", s, re.M)
        if m:
            s = s[:m.start()] + "  alias OrbitalDynamics.Arguments\n" + s[m.start():]
        else:
            m = re.search(r"^defmodule [^\n]* do\n(?:  @moduledoc (?:false|\"\"\"[\s\S]*?\"\"\")\n)?", s, re.M)
            s = s[:m.end()] + "\n  alias OrbitalDynamics.Arguments\n" + s[m.end():]
    open(f, "w").write(s)
    print("rewrote", f, new)
