#!/usr/bin/env python3 -I
"""P5g: drop unused `alias` names and `import ... only:` entries from generated modules.
usage: prune_header.py FILE..."""
import re, sys
for f in sys.argv[1:]:
    s = open(f).read()
    lines = s.split("\n")
    out = []
    for n, l in enumerate(lines):
        rest = "\n".join(x for k, x in enumerate(lines) if k != n and not re.match(r"\s*(alias|import) ", x))
        m = re.match(r"  alias ([\w.]+)\.\{([^}]*)\}$", l)
        if m:
            keep = [x.strip() for x in m.group(2).split(",") if re.search(r"\b%s\b" % x.strip().split(".")[-1], rest)]
            if keep: out.append("  alias %s.{%s}" % (m.group(1), ", ".join(keep)))
            continue
        m = re.match(r"  alias ([\w.]+)$", l)
        if m:
            if re.search(r"\b%s\b" % m.group(1).split(".")[-1], rest): out.append(l)
            continue
        m = re.match(r"  import ([\w.]+), only: \[(.*)\]$", l)
        if m:
            keep = [x.strip() for x in m.group(2).split(",") if re.search(r"(?<![\w.])%s\(" % x.strip().split(":")[0], rest)]
            if keep: out.append("  import %s, only: [%s]" % (m.group(1), ", ".join(keep)))
            continue
        out.append(l)
    open(f, "w").write("\n".join(out))
