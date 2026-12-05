#!/usr/bin/env python3 -I
"""Structural diff of changed schema files against HEAD: python3 -I schema_diff.py [files...]"""
import json, subprocess, sys, glob

def diff(a, b, path="$", out=None):
    out = [] if out is None else out
    if isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b)):
            if k not in a: out.append((path + "." + k, "ADDED", json.dumps(b[k])[:160]))
            elif k not in b: out.append((path + "." + k, "REMOVED", json.dumps(a[k])[:160]))
            else: diff(a[k], b[k], path + "." + k, out)
    elif isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (x, y) in enumerate(zip(a, b)): diff(x, y, "%s[%d]" % (path, i), out)
    elif a != b:
        out.append((path, "CHANGED", json.dumps(a)[:120] + " -> " + json.dumps(b)[:120]))
    return out

files = sys.argv[1:] or subprocess.run(["git", "diff", "--name-only", "--", "packages/orbital_dynamics/schemas"], capture_output=True, text=True).stdout.split()
root = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip()
for f in files:
    old = subprocess.run(["git", "show", "HEAD:" + f], capture_output=True, text=True, cwd=root).stdout
    new = open(root + "/" + f).read()
    print("==", f)
    for p, k, d in diff(json.loads(old), json.loads(new))[:40]:
        print("  ", k, p, d)
