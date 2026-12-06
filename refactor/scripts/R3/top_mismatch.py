#!/usr/bin/env python3 -I
"""R3: report files in packages/orbital_dynamics (lib, test) whose path does not follow their first module name,
and lib modules that are empty shells (no def/defmacro/defstruct/@callback/@type/use/import)."""
import glob, os, re
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
def snake(s): return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", s).lower()
base = f"{ROOT}/packages/orbital_dynamics"
for sub in ("lib", "test"):
    for f in sorted(glob.glob(f"{base}/{sub}/**/*.ex*", recursive=True)):
        if f.endswith("test_helper.exs") or "/support/" in f: continue
        txt = open(f).read()
        m = re.search(r"^defmodule\s+([A-Z][\w.]*)\s+do", txt, re.M)
        if not m: continue
        mod = m.group(1); parts = mod.split(".")
        if parts[:3] == ["Mix", "Tasks", "OrbitalDynamics"]:
            exp = "mix/tasks/orbital_dynamics." + ".".join(snake(x) for x in parts[3:])
        elif parts[:3] == ["Mix", "Tasks", "Orbital"]:
            exp = "mix/tasks/orbital." + ".".join(snake(x) for x in parts[3:])
        else:
            exp = "/".join(snake(x) for x in parts)
        rel = os.path.relpath(f, f"{base}/{sub}")
        got = os.path.splitext(rel)[0]
        if got != exp and not (sub == "test" and got == exp.removesuffix("_test") + "_test"):
            print("PATH", sub, rel, mod)
        if sub == "lib" and not re.search(r"^\s*(def|defp|defmacro|defstruct|@callback|@type|@typep|use |import |alias |@behaviour)", txt.split("\n", 1)[1] if "\n" in txt else "", re.M):
            print("EMPTY", rel, mod)
