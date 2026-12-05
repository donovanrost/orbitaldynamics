#!/usr/bin/env python3
"""B2 step 1: Models.SurfaceSupport -> MissionAnalysis.Support, Scheduling.Work -> MissionAnalysis.Budget."""
import pathlib, re, subprocess
root = pathlib.Path(__file__).resolve().parents[3]
core = root / "packages/orbital_core"
ma = core / "lib/orbital_dynamics/mission_analysis"
def git_mv(a, b): subprocess.check_call(["git", "mv", str(a), str(b)], cwd=root)
git_mv(ma / "models/surface_support.ex", ma / "support.ex")
git_mv(ma / "scheduling/work.ex", ma / "budget.ex")
t = core / "test/orbital_dynamics/mission_analysis/scheduling"
git_mv(t / "work_test.exs", core / "test/orbital_dynamics/mission_analysis/budget_test.exs")
P = "OrbitalDynamics.MissionAnalysis"
for f in list(core.rglob("*.ex")) + list(core.rglob("*.exs")):
    if "_build" in f.parts: continue
    s = f.read_text(); o = s
    s = s.replace(f"{P}.Models.SurfaceSupport", f"{P}.Support")
    s = re.sub(r"\bSurfaceSupport\b", "Support", s)
    s = s.replace(f"{P}.Scheduling.Work", f"{P}.Budget")
    s = s.replace("Scheduling.Work", "Budget")
    s = s.replace(f"{P}.Support.Work", f"{P}.Budget")
    if s != o: f.write_text(s)
