"""D2f: locate the row map literals of the operator review modules (shared by the generator)."""
import re, glob, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from elixir_map import find_matching, entries

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../.."))
OR = ROOT + "/packages/orbital_dynamics/lib/orbital_dynamics/operator_review/"

def literals(src):
    out = []
    for m in re.finditer(r"\n( +)%\{\n", src):
        s = m.end() - 2
        try: e = find_matching(src, s)
        except Exception: continue
        tail = src[e + 1:e + 40]
        if not re.match(r"\s*\|> compact_map\(\)", tail): continue
        # preamble: lines back to the enclosing `fn ... ->` or `do`
        before = src[:m.start() + 1]
        k = max([mm.start() for mm in re.finditer(r"fn \{\w+, index\} ->|fn row ->|fn \{\w+, index\}", before)] or [-1])
        out.append({"start": m.start() + 1, "open": s, "close": e,
                    "end": e + 1 + re.match(r"\s*\|> compact_map\(\)", tail).end(),
                    "entries": entries(src[s + 1:e]), "fn_at": k,
                    "pre": src[k:m.start() + 1] if k >= 0 else ""})
    return out

if __name__ == "__main__":
    for f in sorted(glob.glob(OR + "*.ex")):
        src = open(f).read()
        for l in literals(src):
            if len(l["entries"]) < 12: continue
            pre = " ".join(l["pre"].split())
            print("%-32s %3d  %s" % (os.path.basename(f), len(l["entries"]), pre[:230]))
