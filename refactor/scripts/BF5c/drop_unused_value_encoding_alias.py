#!/usr/bin/env python3
"""BF5c: drop the now-unused ValueEncoding alias from files that no longer call it."""
import re, subprocess, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
files = subprocess.check_output(["grep", "-rl", "ValueEncoding", "packages/orbital_campaign/lib", "packages/orbital_campaign/test",
     "packages/orbital_campaign_evidence/lib", "packages/orbital_campaign_evidence/test"], cwd=root, text=True).split()
for f in files:
    if f.endswith("candidate_refresh/value_encoding.ex"): continue
    p = root / f; s = p.read_text()
    if re.search(r"\bValueEncoding\.", s): continue
    o = s
    s = re.sub(r"^\s*alias [\w.]*\.ValueEncoding\n", "", s, flags=re.M)
    s = re.sub(r",\s*ValueEncoding\b(?=\s*[,}\n])", "", s)  # trailing element
    s = re.sub(r"\bValueEncoding,\s*", "", s)               # leading/middle element
    s = re.sub(r"^\s*ValueEncoding\n", "", s, flags=re.M)
    if s != o: p.write_text(s)
    if "ValueEncoding" in s: print("LEFT", f)
