#!/usr/bin/env python3
"""Delete `def f(args) [when g] do f(args) end` / `, do: f(args)` clauses (self-recursive shims left
after an argument was stripped). usage: dropself.py FILE... ; run until quiet."""
import re, sys

def blocks(t):
    # top-level def blocks at 2-space indent
    out = []
    for m in re.finditer(r"^  defp? (\w+[?!]?)\(", t, re.M):
        start = m.start()
        rest = t[m.end():]
        # one-liner `, do:` ends at newline when balanced; otherwise find "\n  end\n"
        line_end = t.index("\n", start)
        head_one = re.match(r"  defp? \w+[?!]?\(.*\),\s*do: .*$", t[start:line_end])
        if head_one:
            out.append((m.group(1), start, line_end + 1))
            continue
        e = t.find("\n  end\n", start)
        if e == -1:
            continue
        nxt = t.find("\n  def", start + 1)
        out.append((m.group(1), start, e + 7))
    return out

def idents(s):
    return re.findall(r"[a-z_]\w*[?!]?", s)

changed_total = 0
for p in sys.argv[1:]:
    t = open(p).read()
    while True:
        hit = None
        for name, s, e in blocks(t):
            b = t[s:e]
            m = re.match(r"  defp? %s\((.*?)\)(?:\s+when .*?)?(?:,\s*do:\s*|\s+do\s+)%s\((.*?)\)\s*(?:end)?\s*$" % (re.escape(name), re.escape(name)), b, re.S)
            if not m:
                continue
            head = re.sub(r"\\\\ nil", "", m.group(1))
            hargs = [a for a in idents(re.sub(r"%\{\}|%\w+\{\}", "", head)) if a not in ("when", "do", "is_map", "is_list")]
            bargs = idents(m.group(2))
            if hargs and bargs and hargs[-len(bargs):] == bargs or sorted(set(hargs)) == sorted(set(bargs)):
                hit = (s, e)
                break
        if not hit:
            break
        t = t[:hit[0]] + t[hit[1]:].lstrip("\n")
        changed_total += 1
    open(p, "w").write(t)
print("removed", changed_total)
