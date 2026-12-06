#!/usr/bin/env python3
"""C6u2: drop primitive field checks from the top-level pipeline of `validate/3` in a Checks
module. The caller verifies with the equivalence snapshots (a missing derivation shows as
`missing_in_new`) and restores what the spec does not derive.

usage: prune_primitives.py FILE [--keep-fields f1,f2] [--only-first-def]"""
import re, sys
PRUNE = ("require_fields", "expect_equal", "expect_type", "expect_optional_type",
         "expect_non_negative_integer", "expect_optional_non_negative_integer",
         "expect_one_of", "expect_number", "expect_optional_number",
         "validate_string_list_items", "validate_optional_stable_id_list",
         "validate_stable_id_array_map", "validate_optional_stable_id_array_map",
         "validate_stable_ids", "validate_optional_stable_ids", "expect_optional_one_of",
         "expect_optional_probability", "expect_non_negative_number",
         "expect_optional_non_negative_number")

def prune(src, keep):
    m = re.search(r"  def validate\((?:issues, path, \w+)\) do\n    issues\n", src)
    start = m.end() - len("    issues\n")
    # chunk the pipeline: lines at 4-space indent starting with '|>' open a chunk
    lines = src[start:].split("\n")
    out, i, removed = [lines[0]], 1, 0
    chunk = []
    def flush():
        nonlocal chunk, removed
        if not chunk: return
        text = "\n".join(chunk)
        mm = re.match(r"    \|> (\w+)\(", text)
        if mm and mm.group(1) in PRUNE and not any(('"%s"' % k) in text for k in keep):
            removed += 1
        else:
            out.extend(chunk)
        chunk = []
    while i < len(lines):
        ln = lines[i]
        if ln == "  end":
            flush(); out.extend(lines[i:]); break
        if ln.startswith("    |> "):
            flush()
        chunk.append(ln)
        i += 1
    return src[:start] + "\n".join(out), removed

if __name__ == "__main__":
    f = sys.argv[1]
    keep = []
    if "--keep-fields" in sys.argv:
        keep = sys.argv[sys.argv.index("--keep-fields") + 1].split(",")
    s = open(f).read()
    s, n = prune(s, keep)
    open(f, "w").write(s)
    print(f, "removed", n)
