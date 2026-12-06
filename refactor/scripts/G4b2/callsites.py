"""Find FacadeCompat call sites with arity (pipe-aware, capture-aware)."""
import re
PAT = re.compile(r'(?<![\w.])OrbitalDynamics\.FacadeCompat\.(\w+[!?]?)')

def match_paren(s, i):
    """s[i] == '(' ; return index of matching ')' and top-level arg count."""
    depth = 0; args = 0; has = False; j = i
    stack = []
    n = len(s)
    while j < n:
        c = s[j]
        if c == '"':
            if s.startswith('"""', j):
                k = s.find('"""', j + 3); j = k + 3; has = True; continue
            k = j + 1
            while s[k] != '"':
                if s[k] == '\\': k += 1
                elif s.startswith('#{', k):
                    d = 1; k += 2
                    while d:
                        if s[k] == '{': d += 1
                        elif s[k] == '}': d -= 1
                        k += 1
                    continue
                k += 1
            j = k + 1; has = True; continue
        if c == '?' and j + 1 < n and not s[j+1].isspace() and (j == 0 or not (s[j-1].isalnum() or s[j-1] == '_')):
            j += 2 if s[j+1] != '\\' else 3; has = True; continue
        if c == '#':
            j = s.find('\n', j); continue
        if c in '([{':
            depth += 1
            if depth > 1: has = True
        elif c in ')]}':
            depth -= 1
            if depth == 0:
                return j, (args + 1 if has else 0)
        elif c == ',' and depth == 1:
            args += 1
        elif not c.isspace() and depth >= 1:
            has = True
        j += 1
    raise ValueError('unbalanced')

def split_args(s, open_i, close_i):
    """Top-level args of s[open_i+1:close_i] as (start,end) spans; trailing keyword list = one arg."""
    spans = []; depth = 0; start = open_i + 1; j = open_i + 1
    while j < close_i:
        c = s[j]
        if c == '"':
            if s.startswith('"""', j): j = s.find('"""', j + 3) + 3; continue
            k = j + 1
            while s[k] != '"':
                if s[k] == '\\': k += 1
                elif s.startswith('#{', k):
                    d = 1; k += 2
                    while d:
                        if s[k] == '{': d += 1
                        elif s[k] == '}': d -= 1
                        k += 1
                    continue
                k += 1
            j = k + 1; continue
        if c == '?' and j + 1 < close_i and not s[j+1].isspace() and (j == 0 or not (s[j-1].isalnum() or s[j-1] == '_')):
            j += 2 if s[j+1] != '\\' else 3; continue
        if c == '#': j = s.find('\n', j); continue
        if c in '([{': depth += 1
        elif c in ')]}': depth -= 1
        elif c == ',' and depth == 0:
            spans.append((start, j)); start = j + 1
        j += 1
    if s[start:close_i].strip(): spans.append((start, close_i))
    # fold trailing keyword args
    for i, (a, b) in enumerate(spans):
        if re.match(r'\s*(?:[a-z_]\w*|"[^"]*"):\s', s[a:b]) and i > 0 or (i == 0 and re.match(r'\s*[a-z_]\w*:\s', s[a:b])):
            spans = spans[:i] + [(a, spans[-1][1])]
            break
    return spans

def sites(s):
    """yield (start, end_of_name, name, arity, piped, kind) ; kind 'call' or 'capture'"""
    for m in PAT.finditer(s):
        name = m.group(1); e = m.end()
        before = s[:m.start()].rstrip()
        piped = before.endswith('|>')
        capture = before.endswith('&')
        if capture and s[e] == '/':
            ar = int(re.match(r'/(\d+)', s[e:]).group(1))
            yield (m.start(), e, name, ar, False, 'capture', e + len(str(ar)) + 1)
        elif s[e:e+1] == '(':
            close, n = match_paren(s, e)
            n = len(split_args(s, e, close))
            yield (m.start(), e, name, n + (1 if piped else 0), piped, 'call', close)
        else:
            yield (m.start(), e, name, None, piped, 'other', e)
