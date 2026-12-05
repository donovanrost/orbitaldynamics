#!/usr/bin/env python3
"""Remove callback-injection threading from planner modules whose callbacks are all default captures.

usage: decallback.py FILE...   (rewrites in place; prints what is left to fix by hand)

Handles: `defp default_callbacks/callbacks, do: [name: &Mod.fun/N]` tables, wrapper defs
`defp x(a, callbacks), do: callback(callbacks, :x, [a])`, `callback(callbacks, :x, [...])`,
`callbacks.x.(...)`, `var = Keyword.fetch!(callbacks, :x)` + `var.(...)`, and every plain
`callbacks` / `default_callbacks()` / `callbacks()` argument.
"""
import re, sys, os
OPTS = os.environ.get('D3A2_OPTS') == '1'
VARS = '(?:callbacks|opts)' if OPTS else 'callbacks'

MAP = {
    "ValueEncoding.compact_map": "Encoding.compact_map",
    "ValueEncoding.branch_id_fragment": "Branch.fragment",
    "ValueEncoding.encode_value": "Encoding.encode_value",
    "ValueEncoding.stringify_keys": "Encoding.stringify_keys",
}


def skip_string(t, i):
    q = t[i]
    i += 1
    while i < len(t):
        c = t[i]
        if c == "\\":
            i += 2
            continue
        if c == "#" and t[i + 1:i + 2] == "{":
            i = match(t, i + 1, "{", "}") + 1
            continue
        if c == q:
            return i + 1
        i += 1
    return i


def match(t, i, o, c):
    """index of the bracket matching t[i] == o"""
    depth = 0
    while i < len(t):
        ch = t[i]
        if ch == '"':
            i = skip_string(t, i)
            continue
        if ch == "#" and t[i + 1:i + 2] != "{":
            while i < len(t) and t[i] != "\n":
                i += 1
            continue
        if ch == o:
            depth += 1
        elif ch == c:
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ValueError("unbalanced")


def split_args(s):
    out, depth, cur, i = [], 0, "", 0
    while i < len(s):
        ch = s[i]
        if ch == '"':
            j = skip_string(s, i)
            cur += s[i:j]
            i = j
            continue
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        if ch == "," and depth == 0:
            out.append(cur.strip())
            cur = ""
        else:
            cur += ch
        i += 1
    if cur.strip():
        out.append(cur.strip())
    return out


def norm(s):
    return re.sub(r"\s+", "", s)


def parse_table(t):
    allt = {}
    while True:
        t, tab = parse_one(t)
        if tab is None:
            return t, allt
        allt.update(tab)


def parse_one(t):
    m = re.search(r"\n  defp? (?:\w+_)?(?:default_)?callbacks(?:\(\w*\))?(?:,\s*do:\s*|\s+do\s+)", t)
    if not m:
        return t, None
    start = m.start() + 1
    j = m.end()
    while t[j] in " \n":
        j += 1
    if t[j] == "%":
        j += 1
    if t[j] == "[":
        k = match(t, j, "[", "]")
    elif t[j] == "{":
        k = match(t, j, "{", "}")
    else:
        return t, None
    body = t[j + 1:k]
    end = k + 1
    # trailing `end` for do/end form
    rest = t[end:]
    mm = re.match(r"\s*\n  end\n", rest)
    if mm and "do:" not in t[m.start():m.end()]:
        end += mm.end()
    table = {}
    for item in split_args(body):
        mm = re.match(r"([\w?!]+):\s*(.*)$", item, re.S)
        if not mm:
            print("  table entry not understood:", item[:60])
            continue
        table[mm.group(1)] = re.sub(r"\s+", " ", mm.group(2).strip())
    return t[:start] + t[end:].lstrip("\n"), table


def target(cap):
    """&Mod.fun/N -> ('Mod.fun', N) ; else None"""
    m = re.fullmatch(r"&([\w.]+[?!]?)/(\d+)", cap)
    if not m:
        return None
    name = MAP.get(m.group(1), m.group(1))
    return name, int(m.group(2))


def find_calls(t, name, bare=True):
    """yield (start, open_idx, close_idx) of `name(`...`)` calls (not defs)."""
    for m in re.finditer(r"(?<![\w.?!])" + re.escape(name) + r"\(", t):
        o = m.end() - 1
        yield m.start(), o, match(t, o, "(", ")")


import os


def snake(name):
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


def fix_aliases(t, targets, path):
    here = os.path.dirname(os.path.abspath(path))
    group = re.search(r"  alias OrbitalDynamics\.CampaignPlanner\.\{([^}]*)\}", t)
    names = [n.strip() for n in group.group(1).split(",") if n.strip()] if group else []
    body = t.replace(group.group(0), "") if group else t
    used = set(m.group(1) for m in re.finditer(r"(?<![\w.])([A-Z]\w*)[.(]", body)) | set(
        m.group(1) for m in re.finditer(r"(?<![\w.])([A-Z]\w*)\b", body))
    for tg in targets:
        head = tg.split(".")[0]
        if head in used and head not in names and not re.search(r"alias [\w.]*\b%s\b" % head, body) \
           and (os.path.exists(os.path.join(here, snake(head) + ".ex")) or os.path.exists(os.path.join(here, "..", snake(head) + ".ex"))):
            names.append(head)
    names = sorted(n for n in set(names) if n in used)
    if group:
        if names:
            new = "  alias OrbitalDynamics.CampaignPlanner.{\n" + ",\n".join("    " + n for n in names) + "\n  }" if len(names) > 1 else "  alias OrbitalDynamics.CampaignPlanner." + names[0]
        else:
            new = ""
        t = t.replace(group.group(0), new)
    elif names:
        new = "  alias OrbitalDynamics.CampaignPlanner.{" + ", ".join(names) + "}\n" if len(names) > 1 else "  alias OrbitalDynamics.CampaignPlanner." + names[0] + "\n"
        t = re.sub(r"(defmodule [\w.]+ do\n  @moduledoc[^\n]*\n)", lambda m: m.group(1) + "\n" + new, t, count=1)
    return t


def drop_shims(t):
    changed = True
    while changed:
        changed = False
        for m in re.finditer(r"\n  defp? (\w+[?!]?)\(", t):
            name = m.group(1)
            o = m.end() - 1
            c = match(t, o, "(", ")")
            mm = re.match(r"(,\s*do:\s*|\s+do\s+)" + re.escape(name) + r"\(", t[c + 1:])
            if not mm:
                continue
            po = c + 1 + mm.end() - 1
            pc = match(t, po, "(", ")")
            end = pc + 1
            if "do:" not in mm.group(1):
                me = re.match(r"\s*end\n", t[end:])
                if not me:
                    continue
                end += me.end() - 1
            if norm(t[o + 1:c]) == norm(t[po + 1:pc]):
                t = t[:m.start()] + t[end:]
                changed = True
                break
    return t


def drop_unused_aliases(t):
    def used(name, body):
        return re.search(r"(?<![\w.])%s\b" % re.escape(name), body) is not None

    def strip_group(m):
        names = [n.strip() for n in m.group(2).split(",") if n.strip()]
        rest = t.replace(m.group(0), "")
        keep = [n for n in names if used(n.split(".")[0], rest)]
        if keep == names:
            return m.group(0)
        if not keep:
            return ""
        if len(keep) == 1:
            return "  alias " + m.group(1) + "." + keep[0] + "\n"
        return "  alias " + m.group(1) + ".{" + ", ".join(keep) + "}\n"

    t = re.sub(r"  alias ([\w.]+)\.\{([^}]*)\}\n", strip_group, t)

    def strip_single(m):
        name = m.group(3) or m.group(2).split(".")[-1]
        rest = t.replace(m.group(0), "")
        return m.group(0) if used(name, rest) else ""

    t = re.sub(r"  alias (([\w.]+))(?:, as: (\w+))?\n", strip_single, t)
    return t


GLOBAL = {}
ARITY = {}
VALUES = {}   # key -> expression replacing Keyword.fetch!(callbacks, :key)


def load_overrides():
    """D3C1_OVERRIDES file: `key=Mod.fun/N` (capture) or `key=value:Expr` (value expression)."""
    path = os.environ.get('D3C1_OVERRIDES')
    if not path:
        return
    for line in open(path):
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        k, v = line.split('=', 1)
        if v.startswith('value:'):
            VALUES[k] = v[6:]
        else:
            r = target(v if v.startswith('&') else '&' + v)
            GLOBAL[k] = r[0]
            ARITY[k] = r[1]


OVERRIDE_KEYS = set()


def collect(path):
    _, table = parse_table(open(path).read())
    for k, cap in table.items():
        r = target(cap)
        if r:
            if GLOBAL.get(k, r[0]) != r[0]:
                print(f"  conflicting callback {k}: {GLOBAL[k]} vs {r[0]}")
            GLOBAL.setdefault(k, r[0])
            ARITY.setdefault(k, r[1])
        else:
            print(f"  non-capture callback {k} in {path}: {cap[:70]}")


def process(path):
    t = open(path).read()
    t, table = parse_table(t)
    tg = dict(GLOBAL)
    for k, cap in table.items():
        r = target(cap)
        if r and k not in OVERRIDE_KEYS:
            tg[k] = r[0]
            ARITY[k] = r[1]
    # wrapper defs
    wrappers = {}
    changed = True
    for m in list(re.finditer(r"\n  defp (\w+[?!]?)\(", t)):
        name = m.group(1)
        o = m.end() - 1
        c = match(t, o, "(", ")")
        params = split_args(t[o + 1:c])
        if not params or params[-1] != "callbacks":
            continue
        mm = re.match(r",\s*do:\s*callback\(", t[c + 1:])
        if not mm:
            mm = re.match(r"\s+do\s+callback\(", t[c + 1:])
            if not mm:
                continue
        po = c + 1 + mm.end() - 1
        pc = match(t, po, "(", ")")
        cargs = split_args(t[po + 1:pc])
        if len(cargs) != 3 or cargs[0] != "callbacks" or not cargs[1].startswith(":"):
            continue
        key = cargs[1][1:]
        inner = split_args(cargs[2].strip()[1:-1])
        if [norm(x) for x in inner] != [norm(x) for x in params[:-1]]:
            print(f"  wrapper {name} reorders args; kept")
            continue
        if key in tg:
            wrappers[(name, len(params) - 1)] = tg[key]
    # delete wrapper defs
    for (name, ar), tgt in wrappers.items():
        pat = re.compile(r"\n  defp " + re.escape(name) + r"\(")
        while True:
            hit = None
            for m in pat.finditer(t):
                o = m.end() - 1
                c = match(t, o, "(", ")")
                params = split_args(t[o + 1:c])
                if len(params) == ar + 1 and params[-1] == "callbacks":
                    mm = re.match(r"(,\s*do:|\s+do)\s+callback\(", t[c + 1:])
                    if mm:
                        po = c + 1 + mm.end() - 1
                        pc = match(t, po, "(", ")")
                        end = pc + 1
                        if "do:" not in mm.group(1):
                            end = t.index("end", end) + 3
                        hit = (m.start(), end)
                        break
            if not hit:
                break
            t = t[:hit[0]] + t[hit[1]:]
    # callback(callbacks, :k, [args])
    while True:
        done = True
        for s, o, c in find_calls(t, "callback"):
            a = split_args(t[o + 1:c])
            if len(a) == 3 and a[0] == "callbacks" and a[1][1:] in tg:
                inner = a[2].strip()[1:-1]
                t = t[:s] + f"{tg[a[1][1:]]}({inner})" + t[c + 1:]
                done = False
                break
        if done:
            break
    # callbacks.key.(args) / callbacks[:key].(args)
    for k, g in tg.items():
        t = re.sub(r"callbacks\.%s\.\(" % k, g + "(", t)
        t = re.sub(r"callbacks\[:%s\]\.\(" % k, g + "(", t)
        t = re.sub(r"callbacks\.%s\.\(\)" % k, g + "()", t)
        t = re.sub(r"\|>\s*" + g + r"\(\)", "|> " + g + "()", t)
    def pipe_form(m):
        k = m.group(1)
        return f"{tg[k]}({m.group(2)})" if k in tg else m.group(0)
    t = re.sub(r"callbacks\s*\|>\s*Keyword\.fetch!\(:([\w?!]+)\)\s*\|>\s*then\(&\s*&1\.\((.*?)\)\)", pipe_form, t)
    # value entries: `var = Keyword.fetch!(callbacks, :k)` and inline fetches
    for key, expr in VALUES.items():
        for m in list(re.finditer(r"\n\s+([\w?!]+) =\s*Keyword\.fetch!\(" + VARS + r", :%s\)" % re.escape(key), t)):
            var = m.group(1)
            t = re.sub(r"\n\s+%s =\s*Keyword\.fetch!\(" % re.escape(var) + VARS + r", :%s\)" % re.escape(key), "", t)
            t = re.sub(r"(?<![\w.:&@\"])%s(?![\w.?!(:\"])(?!\s*=[^=])" % re.escape(var), expr, t)
        t = re.sub(r"Keyword\.fetch!\(" + VARS + r", :%s\)" % re.escape(key), expr, t)
    # var = Keyword.fetch!(callbacks, :k)
    for m in list(re.finditer(r"\n\s+([\w?!]+) =\s*Keyword\.fetch!\(" + VARS + r", :([\w?!]+)\)", t)):
        var, key = m.group(1), m.group(2)
        if key not in tg:
            continue
        t = re.sub(r"\n\s+%s =\s*Keyword\.fetch!\(" % re.escape(var) + VARS + r", :%s\)" % re.escape(key), "", t)
        t = re.sub(r"(?<![\w.])%s\.\(" % re.escape(var), tg[key] + "(", t)
        t = re.sub(r"(?<![\w.:&@\"])%s(?![\w.?!(:\"])(?!\s*=[^=])" % re.escape(var), "&%s/%d" % (tg[key], ARITY[key]), t)
    # inline Keyword.fetch!(callbacks, :k).(args) and bare Keyword.fetch!(callbacks, :k)
    for k, g in tg.items():
        t = re.sub(r"Keyword\.fetch!\(" + VARS + r", :%s\)\.\(" % re.escape(k), g + "(", t)
        if k in ARITY:
            t = re.sub(r"Keyword\.fetch!\(" + VARS + r", :%s\)" % re.escape(k), "&%s/%d" % (g, ARITY[k]), t)
    # wrapper call sites
    for (name, ar), tgt in wrappers.items():
        while True:
            hit = None
            for s, o, c in find_calls(t, name):
                a = split_args(t[o + 1:c])
                piped = re.search(r"\|>\s*$", t[:s]) is not None
                if len(a) == ar + 1 - (1 if piped else 0) and a and a[-1] == "callbacks":
                    hit = (s, o, c, a)
                    break
            if not hit:
                break
            s, o, c, a = hit
            t = t[:s] + tgt + "(" + ", ".join(a[:-1]) + ")" + t[c + 1:]
    t = re.sub(r"\n\s+callbacks = callbacks!\(opts\)\n", "\n", t)
    t = re.sub(r"\n  defp callbacks!\(opts\) do\n.*?\n  end\n", "\n", t, flags=re.S)
    t = re.sub(r",\s*callbacks!\(opts\)", "", t)
    t = re.sub(r",\s*opts \\\\ default_callbacks\(\)", "", t)
    # strip remaining callbacks args
    t = re.sub(r"\s+and is_list\(callbacks\)", "", t)
    t = re.sub(r"\s+when is_list\(callbacks\)", "", t)
    if OPTS:
        t = re.sub(r"\s+and is_list\(opts\)", "", t)
        t = re.sub(r"\s+when is_list\(opts\)", "", t)
    CB = r"_?(?:\w+_)?(?:default_)?callbacks(?:\(\))?" + ("|_?opts" if OPTS else "")
    CB = "(?:" + CB + ")"
    D = r"(?:\s*\\\\\s*\w*callbacks\(\))?"
    for _ in range(2):
        t = re.sub(r",\s*" + CB + D + r"(?=\s*\))", "", t)
        t = re.sub(r"\(\s*" + CB + D + r"\s*,\s*", "(", t)
        t = re.sub(r"\(\s*" + CB + D + r"\s*\)", "()", t)
        t = re.sub(r",\s*" + CB + D + r"\s*,", ",", t)
    t = re.sub(r"\n  defp callback\(name, args\) do\n.*?\n  end\n", "\n", t, flags=re.S)
    # self-recursive shims
    t = re.sub(r"\n  defp? (\w+[?!]?)\(([^()\n]*)\), do: \1\(\2\)\n", "\n", t)
    t = re.sub(r"(\(|, )_callbacks\)", lambda m: "()" if m.group(1) == "(" else ")", t)
    t = t.replace(", _callbacks)", ")")
    # aliases
    for mod, alias_line in (("Encoding.", "alias Orbital.Artifact.Encoding"), ("Branch.fragment", "alias Orbital.Lineage.Branch")):
        if mod in t and alias_line not in t:
            t = re.sub(r"(defmodule [\w.]+ do\n  @moduledoc[^\n]*\n)", r"\1\n  " + alias_line + "\n", t, count=1) if "@moduledoc false" in t else t
    t = drop_shims(t)
    t = fix_aliases(t, set(tg.values()), path)
    t = drop_unused_aliases(t)
    left = [i + 1 for i, l in enumerate(t.split("\n")) if re.search(r"callbacks|callback\(", l)]
    if left:
        print(f"  {path}: callbacks still on lines {left[:20]}")
    open(path, "w").write(t)


for p in sys.argv[1:]:
    collect(p)
load_overrides()
OVERRIDE_KEYS.update(k for k in GLOBAL if os.environ.get('D3C1_OVERRIDES') and re.search(r'^%s=' % re.escape(k), open(os.environ['D3C1_OVERRIDES']).read(), re.M))
for p in sys.argv[1:]:
    print(p)
    process(p)
