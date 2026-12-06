#!/usr/bin/env python3 -I
"""R3: git mv files in the R2 packages whose path does not follow their (first) module name.
lib: Orbital.A.B.C -> lib/orbital/a/b/c.ex ; Mix.Tasks.Orbital.X.Y -> lib/mix/tasks/orbital.x.y.ex
test: same under test/, with _test suffix for modules ending in Test.
Usage: move_mismatched.py [--dry-run]"""
import glob, os, re, subprocess, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
PKGS = """orbital_bench orbital_cadence orbital_campaign orbital_campaign_evidence orbital_replanning orbital_review orbital_studies orbital_evidence""".split()
def snake(s): return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", s).lower()
dry = "--dry-run" in sys.argv
for p in PKGS:
    for sub in ("lib", "test"):
        for f in sorted(glob.glob(f"{ROOT}/packages/{p}/{sub}/**/*.ex*", recursive=True)):
            if f.endswith("test_helper.exs") or "/support/" in f: continue
            m = re.search(r"^defmodule\s+([A-Z][\w.]*)\s+do", open(f).read(), re.M)
            if not m: continue
            mod = m.group(1); parts = mod.split(".")
            ext = os.path.splitext(f)[1]
            if parts[:3] == ["Mix", "Tasks", "Orbital"] or parts[:2] == ["Mix", "Tasks"]:
                name = "orbital." + ".".join(snake(x) for x in parts[3:]) if parts[2] == "Orbital" else None
                if name is None: continue
                rel = f"mix/tasks/{name}"
            else:
                rel = "/".join(snake(x) for x in parts)
            if rel.endswith("_test") is False and mod.endswith("Test"): pass
            new = f"{ROOT}/packages/{p}/{sub}/{rel}{ext}"
            if sub == "test" and not new.endswith("_test.exs") and mod.endswith("Test"):
                pass
            if new == f: continue
            if os.path.exists(new): print("COLLISION", os.path.relpath(f, ROOT), "->", os.path.relpath(new, ROOT)); continue
            print(os.path.relpath(f, ROOT), "->", os.path.relpath(new, ROOT))
            if not dry:
                os.makedirs(os.path.dirname(new), exist_ok=True)
                subprocess.run(["git", "mv", f, new], check=True, cwd=ROOT)
