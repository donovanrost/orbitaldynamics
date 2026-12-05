#!/usr/bin/env python3
"""B2 step 2: Attitude.{Motion,RigidBody,SavedMotion} -> MissionAnalysis.Motion{,.RigidBody,.SavedMotion}."""
import pathlib, re, subprocess
root = pathlib.Path(__file__).resolve().parents[3]
core = root / "packages/orbital_core"
ma = core / "lib/orbital_dynamics/mission_analysis"
def git_mv(a, b):
    b.parent.mkdir(parents=True, exist_ok=True)
    subprocess.check_call(["git", "mv", str(a), str(b)], cwd=root)
git_mv(ma / "attitude/motion.ex", ma / "motion.ex")
git_mv(ma / "attitude/rigid_body.ex", ma / "motion/rigid_body.ex")
git_mv(ma / "attitude/saved_motion.ex", ma / "motion/saved_motion.ex")
git_mv(core / "test/orbital_dynamics/mission_analysis/attitude/motion_test.exs",
       core / "test/orbital_dynamics/mission_analysis/motion_test.exs")
P = "OrbitalDynamics.MissionAnalysis"
groups = {
    "Attitude.{Policy, Motion}": ("Attitude.Policy", ["Motion"]),
    "Attitude.{RigidBody, Motion, Policy, Profile}": ("Attitude.{Policy, Profile}", ["Motion", "Motion.RigidBody"]),
    "Attitude.{Motion, RigidBody}": (None, ["Motion", "Motion.RigidBody"]),
    "Attitude.{Motion, Profile, Policy}": ("Attitude.{Profile, Policy}", ["Motion"]),
    "Attitude.{Horizon, Motion, Profile}": ("Attitude.{Horizon, Profile}", ["Motion"]),
    "Attitude.{Motion, Profile, Horizon}": ("Attitude.{Profile, Horizon}", ["Motion"]),
    "{Asset, Attitude.Motion}": ("Asset", ["Motion"]),
}
for f in list(core.rglob("*.ex")) + list(core.rglob("*.exs")):
    if "_build" in f.parts: continue
    s = f.read_text(); o = s
    for old, (keep, new) in groups.items():
        for m in re.finditer(r"^( *)alias " + re.escape(P) + r"\." + re.escape(old) + r"\s*$", s, re.M):
            ind = m.group(1)
            lines = [f"{ind}alias {P}.{keep}" if keep else None] + [f"{ind}alias {P}.{n}" for n in new]
            s = s.replace(m.group(0), "\n".join(l for l in lines if l))
    s = s.replace(f"{P}.Attitude.SavedMotion", f"{P}.Motion.SavedMotion")
    s = s.replace(f"{P}.Attitude.RigidBody", f"{P}.Motion.RigidBody")
    s = s.replace(f"{P}.Attitude.Motion", f"{P}.Motion")
    if s != o: f.write_text(s)
