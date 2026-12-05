"""C5c2: replace literal vocabularies in generated spec files by producer capability sources.

usage: sourceify.py caps.json Module.Prefix file.ex...   (first match wins; family module first)
Replaces `enum([..])` and `const: [..]|%{..}` literals equal to a `capabilities/0` entry.
"""
import json, re, sys

caps = json.load(open(sys.argv[1]))
fam = sys.argv[2]
files = sys.argv[3:]
order = [fam] + [m for m in caps if m != fam]

def lookup(val, allow_single):
    if isinstance(val, list) and len(val) < 2 and not allow_single:
        return None
    for m in order:
        for k, v in caps[m].items():
            if v == val and v not in ([], {}):
                short = m.replace("Elixir.", "")
                return "{%s, :capabilities, [], :%s}" % (short, k)
    return None

def balanced(s, i):
    open_c = s[i]
    close_c = ']' if open_c == '[' else '}'
    depth = 0
    in_str = False
    j = i
    while j < len(s):
        c = s[j]
        if in_str:
            if c == '\\': j += 1
            elif c == '"': in_str = False
        else:
            if c == '"': in_str = True
            elif c in '[{': depth += 1
            elif c in ']}':
                depth -= 1
                if depth == 0: return j
        j += 1
    raise ValueError

def parse(lit):
    js = lit.replace('%{', '{')
    js = re.sub(r'"\s*=>\s*', '": ', js)
    try:
        return json.loads(js)
    except Exception:
        return None

for f in files:
    s = open(f).read()
    out, i, n = [], 0, 0
    pat = re.compile(r'(enum\(|const: )(?=[\[%])')
    while True:
        m = pat.search(s, i)
        if not m:
            out.append(s[i:]); break
        start = m.end()
        if s[start] == '%': lit_start = start + 1; end = balanced(s, lit_start)
        else: lit_start = start; end = balanced(s, start)
        lit = s[start:end + 1]
        val = parse(lit)
        before = s[max(0, m.start() - 9):m.start()]
        allow_single = before.endswith('list_of(')
        src = lookup(val, allow_single) if val is not None else None
        out.append(s[i:m.start()])
        if src:
            n += 1
            out.append(m.group(1) + (src if m.group(1).startswith('enum') else '{:source, %s}' % src))
        else:
            out.append(s[m.start():end + 1])
        i = end + 1
    open(f, 'w').write(''.join(out))
    print(f, n)
