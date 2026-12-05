"""B3b step 1: git mv files out of packages/orbital_mission_analysis into the split packages."""
import glob, os, subprocess, sys
sys.path.insert(0, os.path.dirname(__file__))
from assign import *

ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
os.chdir(os.path.join(ROOT, "packages/orbital_mission_analysis"))

def mv(src, pkg, dest=None):
    if pkg == "engine":
        return
    dest = os.path.join("..", DIRS[pkg], dest or src)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    subprocess.check_call(["git", "mv", src, dest])

for f in sorted(glob.glob("lib/**/*.ex", recursive=True)):
    mv(f, lib_pkg(f))
for f in sorted(glob.glob("test/**/*_test.exs", recursive=True)):
    mv(f, test_pkg(f, open(f).read()))
mv("test/support/independent_plan_fixture.ex", "ref")
for f in sorted(glob.glob("priv/studies/*.json")):
    mv(f, study_pkg(os.path.basename(f)[:-5]))
for d in sorted(glob.glob("priv/validation/*")):
    mv(d, "ref")
for f in sorted(glob.glob("dev/*.exs")):
    mv(f, "bench")
