#!/usr/bin/env python3
"""Apply the mechanical fixes of `mix compile` warnings after decallback.py:
unused private functions are deleted, unused variables get an underscore.
usage: mix compile ... 2>&1 | fixwarn.py   (run from the package dir)"""
import re, sys, collections

text = sys.stdin.read()
blocks = re.split(r"\n(?=\s*(?:warning|error):)", text)
fixes = collections.defaultdict(list)
for b in blocks:
    m = re.search(r"(?:warning|error): function (\w+[?!]?)/(\d+) is unused", b)
    loc = re.search(r"└─ (lib/\S+?):(\d+):(\d+)", b)
    if m and loc:
        fixes[loc.group(1)].append(("fn", m.group(1), int(m.group(2)), int(loc.group(2))))
    m = re.search(r'warning: variable "(\w+)" is unused', b)
    if m and loc:
        fixes[loc.group(1)].append(("var", m.group(1), 0, int(loc.group(2)), int(loc.group(3))))


def def_extent(lines, i):
    """index one past the last line of the def starting at lines[i]"""
    first = lines[i]
    depth = 0
    j = i
    # a def with `, do:` that is balanced on its own lines
    while j < len(lines):
        l = lines[j]
        j += 1
        if j - 1 == i and re.search(r"\bdo\s*$", l):
            k = j
            while k < len(lines) and not re.match(r"  end\s*$", lines[k]):
                k += 1
            return k + 1
        if "do:" in l or j - 1 > i:
            # continue while the expression is open (ends with , or |> or an operator)
            if not re.search(r"(,|\|>|\\\\|\band|\bor|=|\(|\[|\{|do:)\s*$", l):
                nxt = lines[j] if j < len(lines) else ""
                if re.match(r"\s+(\|>|do:)", nxt):
                    continue
                return j
    return j


for b in blocks:
    m = re.search(r"warning: unused alias (\w+)", b)
    loc = re.search(r"└─ (lib/\S+?):(\d+):(\d+)", b)
    if m and loc:
        fixes[loc.group(1)].append(("alias", m.group(1), 0, int(loc.group(2))))

for path, items in fixes.items():
    lines = open(path).read().split("\n")
    kill = set()
    for it in sorted(items, key=lambda x: -x[3]):
        if it[0] == "alias":
            _, name, _, ln = it
            i = ln - 1
            l = lines[i]
            if "{" in l and "}" in l:
                names = [n.strip() for n in l[l.index("{") + 1:l.index("}")].split(",")]
                names = [n for n in names if n != name]
                head = l[:l.index("{")]
                lines[i] = head + "{" + ", ".join(names) + "}" if len(names) > 1 else (head[:-1] + "." + names[0] if names else None)
                if lines[i] is None:
                    kill.add(i)
            elif re.match(r"\s+alias [\w.]+(, as: \w+)?$", l):
                kill.add(i)
            else:  # multi-line group: drop the item line
                j = i
                while j < len(lines) and not lines[j].strip().startswith("}"):
                    if lines[j].strip().rstrip(",") == name:
                        kill.add(j)
                    j += 1
            continue
        if it[0] == "var":
            _, name, _, ln, col = it
            l = lines[ln - 1]
            if l[col - 1:col - 1 + len(name)] == name:
                lines[ln - 1] = l[:col - 1] + "_" + l[col - 1:]
        else:
            _, name, ar, ln = it
            i = ln - 1
            while True:
                if not re.match(r"\s+defp %s\(" % re.escape(name), lines[i]):
                    break
                e = def_extent(lines, i)
                kill.update(range(i, e))
                # blank line after
                while e < len(lines) and lines[e].strip() == "" and e + 1 < len(lines) and re.match(r"\s+defp %s\(" % re.escape(name), lines[e + 1]):
                    kill.add(e)
                    e += 1
                i = e
                if i >= len(lines):
                    break
    if kill:
        lines = [l for k, l in enumerate(lines) if k not in kill]
    open(path, "w").write("\n".join(lines))
    print("fixed", path, len(items))
