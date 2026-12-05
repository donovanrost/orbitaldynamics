"""A2: remove aliases / module attributes / private functions that became unused after the
helper replacement.  Usage: python3 -I cleanup_warnings.py <package-dir>   (runs mix compile
repeatedly until no more of those warnings remain)."""
import os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parse import clauses

pkg = sys.argv[1]
for _ in range(6):
    out = subprocess.run(["mix", "compile", "--force"], cwd=pkg, capture_output=True, text=True,
                         env=os.environ).stderr
    out = re.sub(r"\x1b\[[0-9;]*m", "", out)
    hits = re.findall(r"warning: (unused alias (\w+)|module attribute @(\w+) was set but never used|function (\w+[?!]?)/(\d+) is unused)[^\n]*\n(?:.*\n)*?\s*└─ (lib/[^\s:]+\.ex):(\d+)", out)
    if not hits:
        break
    byfile = {}
    for h in hits:
        byfile.setdefault(h[5], []).append(h)
    for rel, hs in byfile.items():
        path = os.path.join(pkg, rel)
        text = open(path).read(); L = text.split("\n"); drop = set()
        cls = clauses(text)
        for h in hs:
            line = int(h[6]) - 1
            if h[1]:  # alias
                l = L[line]
                m = re.match(r"(\s*)alias ([\w.]+)\.\{([^}]*)\}", l)
                if m:
                    parts = [p.strip() for p in m.group(3).split(",") if p.strip() and p.strip().split(".")[-1] != h[1]]
                    L[line] = f"{m.group(1)}alias {m.group(2)}.{{{', '.join(parts)}}}" if len(parts) > 1 else (f"{m.group(1)}alias {m.group(2)}.{parts[0]}" if parts else None)
                    if L[line] is None: drop.add(line)
                elif re.match(r"\s*alias .*\{\s*$", l):
                    k = line + 1
                    while not L[k].strip().startswith("}"):
                        if L[k].strip().rstrip(",") == h[1]: drop.add(k)
                        k += 1
                elif re.match(r"\s*alias ", l):
                    drop.add(line)
            elif h[2]:
                drop.add(line)
                if line + 1 < len(L) and L[line + 1].strip() == "" and (line == 0 or L[line - 1].strip() == ""): drop.add(line + 1)
            else:
                for c in cls:
                    if c["name"] == h[3] and c["arity"] == int(h[4]) :
                        a = c["start"]
                        while a > 0 and re.match(r"\s*(@doc false|@spec .*)$", L[a - 1]): a -= 1
                        for k in range(a, c["end"]): drop.add(k)
                        if c["end"] < len(L) and L[c["end"]].strip() == "": drop.add(c["end"])
        open(path, "w").write("\n".join(l for k, l in enumerate(L) if k not in drop and l is not None))
    subprocess.run(["mix", "format"], cwd=pkg)
print("done")
