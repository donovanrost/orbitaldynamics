"""B3b step 2: point study and validation paths at the package that now owns the data."""
import glob, os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(__file__))
from assign import DIRS, study_pkg

ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
os.chdir(ROOT)
OWNER_APP = {"reflector": "orbital_reflector", "ref": "orbital_mission_reference"}

def owner(name):
    return OWNER_APP[study_pkg(name)]

APP_DIR = re.compile(r'Application\.app_dir\(\s*:orbital_mission_analysis,(\s*)"priv/(studies|validation)/([^"]*)"')
LIT = re.compile(r'(?<!app_dir\()(?<![\w/.])"priv/studies/([A-Za-z0-9_]+)\.json"')

VAL = re.compile(r'(?<![\w/.])"priv/validation/([^"]*)"')

def fix(path, pkg):
    s = open(path).read()
    def app(m):
        kind, rest = m[2], m[3]
        if kind == "validation":
            a = "orbital_mission_reference"
        else:
            a = owner(os.path.basename(rest)[:-5] if rest.endswith(".json") else rest)
        return f'Application.app_dir(:{a},{m[1]}"priv/{kind}/{rest}"'
    t = APP_DIR.sub(app, s)
    def val(m):
        tail = ' <> "/"' if m[1].endswith("/") else ""
        return f'Application.app_dir(:orbital_mission_reference, "priv/validation/{m[1].rstrip("/")}"){tail}'
    def lit(m):
        o = owner(m[1])
        if o == pkg and "/test/support/" not in path:
            return m[0]
        return f'Application.app_dir(:{o}, "priv/studies/{m[1]}.json")'
    # skip literals already wrapped by app_dir( :x, "..."  )
    parts = re.split(r'(Application\.app_dir\([^)]*\))', t)
    t = "".join(
        p if p.startswith("Application.app_dir(") else LIT.sub(lit, VAL.sub(val, p) if pkg != "orbital_mission_reference" else p)
        for p in parts
    )
    if t != s:
        open(path, "w").write(t)
        print("rewrote", path)

for pkg in ("orbital_mission_reference", "orbital_bench", "orbital_reflector", "orbital_mission_verification"):
    for pat in ("lib/**/*.ex", "test/**/*.ex*", "dev/*.exs", "priv/validation/**/*.exs"):
        for f in glob.glob(f"packages/{pkg}/{pat}", recursive=True):
            fix(f, pkg)
