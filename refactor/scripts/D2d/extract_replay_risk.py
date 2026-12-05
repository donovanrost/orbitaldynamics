"""D2d: summarise the row maps of the old *_replay_risk modules (analysis aid)."""
import re, glob, sys, json
sys.path.insert(0, 'refactor/scripts/D2d')
from oldsrc import read

def split_top(s):
    parts, depth, cur, instr = [], 0, "", False
    i = 0
    while i < len(s):
        c = s[i]
        if instr:
            cur += c
            if c == "\\": cur += s[i+1]; i += 1
            elif c == '"': instr = False
        else:
            if c == '"': instr = True; cur += c
            elif c in "([{": depth += 1; cur += c
            elif c in ")]}": depth -= 1; cur += c
            elif c == "," and depth == 0: parts.append(cur); cur = ""
            else: cur += c
        i += 1
    if cur.strip(): parts.append(cur)
    return parts

def analyse(path):
    s = read(path)
    res = []
    for m in re.finditer(r'%\{\n\s*"type" =>', s):
        start = m.start() + 1
        depth, i = 0, start
        while True:
            c = s[i]
            if c == "{": depth += 1
            elif c == "}":
                depth -= 1
                if depth == 0: break
            i += 1
        body = s[start+1:i]
        entries = {}
        order = []
        for part in split_top(body):
            k, _, v = part.partition("=>")
            k = k.strip().strip('"'); v = re.sub(r"\s+", " ", v.strip())
            entries[k] = v; order.append(k)
        copy, const, other = [], {}, {}
        for k in order:
            v = entries[k]
            if v == f'Map.get(replay_summary, "{k}")': copy.append(k)
            elif re.fullmatch(r'"[^"]*"', v): const[k] = v
            else: other[k] = v
        res.append(dict(copy=copy, const=const, other=other))
    return res

if __name__ == "__main__":
    for p in sys.argv[1:]:
        print("=====", p)
        for r in analyse(p):
            print(json.dumps(r, indent=1))
