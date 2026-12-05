#!/usr/bin/env python3 -I
"""Removes contract entries and their validate_contract clauses from a registry contract module.

    python3 -I remove_registry.py <file.ex> <contract.v1> [<contract.v1> ...]

Entry: `"name" => %{ ... }` inside contracts/0 (balanced braces). Clause: `def validate_contract("name", ...) do ... end`.
Run `mix format` afterwards (trailing comma of the last entry is repaired here).
"""
import re, sys

path, names = sys.argv[1], sys.argv[2:]
src = open(path).read()

def match_close(s, i, open_c, close_c):
    depth = 0
    j = i
    in_str = False
    while j < len(s):
        c = s[j]
        if in_str:
            if c == '\\': j += 1
            elif c == '"': in_str = False
        elif c == '"': in_str = True
        elif c == open_c: depth += 1
        elif c == close_c:
            depth -= 1
            if depth == 0: return j
        j += 1
    raise ValueError("unbalanced")

for name in names:
    # entry
    m = re.search(r'\n[ ]*"%s" => %%\{' % re.escape(name), src)
    if m:
        brace = src.index('{', m.start() + len(m.group(0)) - 1)
        end = match_close(src, brace, '{', '}')
        tail = end + 1
        if src[tail] == ',': tail += 1
        src = src[:m.start()] + src[tail:]
    # clause(s)
    while True:
        m = re.search(r'\n(  @impl true\n)?  def validate_contract\("%s",' % re.escape(name), src)
        if not m: break
        # find `do` at end of head, either `do:` one-liner or do ... end block
        head_end = src.index('\n', m.end())
        # Locate end of clause: next "\n  end\n" at 2-space indent or one-liner do:
        seg = src[m.start() + 1:]
        if re.match(r'(  @impl true\n)?  def validate_contract\([^\n]*\), do:', seg):
            # one-liner possibly continuing on following indented lines
            k = head_end
            while src[k + 1:k + 5] == '    ': k = src.index('\n', k + 1)
            end = k
        else:
            e = re.search(r'\n  end\n', src[m.end():])
            end = m.end() + e.start() + len('\n  end')
        keep_impl = m.group(1) is not None
        src = src[:m.start()] + ('\n  @impl true' if keep_impl and False else '') + src[end:]
        if keep_impl:
            pass
# a removed first clause takes its @impl with it: restore it on the first remaining clause
if '@impl true\n  def validate_contract(' not in src and '  def validate_contract(' in src:
    src = src.replace('  def validate_contract(', '  @impl true\n  def validate_contract(', 1)
# repair trailing comma before closing of the map and empty-line artefacts
src = re.sub(r',(\s*\n\s*\}\n\s*end)', r'\1', src)
open(path, 'w').write(src)
