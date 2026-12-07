#!/usr/bin/env python3 -I
"""P5f: prune primitive pipeline chunks inside named functions of a Checks/contract module.
usage: prune_chunks.py FILE FUNC[:SKIP_SUBSTR,..] ...
A chunk is a `|> name(` step at the function's pipeline indent through the line before the next
step. Steps named in PRUNE are removed unless their text contains a SKIP substring."""
import re, sys
PRUNE = {"require_fields", "expect_equal", "expect_type", "expect_optional_type",
         "expect_non_negative_integer", "expect_optional_non_negative_integer", "expect_one_of",
         "expect_number", "validate_closed_map", "validate_proper_string_list",
         "validate_proper_stable_id_list", "validate_string_list_items"}

def prune_func(src, fn, skips):
    m = re.search(r"  defp? %s\(.*?\) do\n" % fn, src)
    start = m.end()
    end = src.index("\n  end\n", start)
    body = src[start:end].split("\n")
    out, chunk, removed = [], [], 0
    def flush():
        nonlocal chunk, removed
        if not chunk: return
        text = "\n".join(chunk)
        mm = re.match(r"\s*\|> (\w+)\(", text)
        if mm and mm.group(1) in PRUNE and not any(k in text for k in skips):
            removed += 1
        else:
            out.extend(chunk)
        chunk = []
    indent = None
    for ln in body:
        mm = re.match(r"(\s*)\|> ", ln)
        if mm and (indent is None or mm.group(1) == indent):
            indent = mm.group(1); flush()
        elif not mm and not ln.startswith(indent or "\0") and chunk:
            flush()
        chunk.append(ln) if (mm and mm.group(1) == indent) or chunk else out.append(ln)
    flush()
    return src[:start] + "\n".join(out) + src[end:], removed

f = sys.argv[1]
s = open(f).read()
for a in sys.argv[2:]:
    fn, _, sk = a.partition(":")
    s, n = prune_func(s, fn, [x for x in sk.split(",") if x])
    print(f, fn, "removed", n)
open(f, "w").write(s)
