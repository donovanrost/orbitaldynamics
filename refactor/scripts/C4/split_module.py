#!/usr/bin/env python3 -I
"""C4 helper: move named top-level functions out of an Elixir module into new modules.

split_module.py SRC.ex SPEC.json
SPEC = {"moves": [{"module": "X.New", "path": "lib/.../new.ex", "doc": "...",
                   "functions": ["name", ...], "header": "<imports/aliases text>"}]}
Functions are matched by name (all arities/clauses, with their leading @doc/@spec lines).
The functions are removed from SRC; the remaining text is written back.
"""
import json, re, sys

src_path, spec_path = sys.argv[1:3]
text = open(src_path).read()
spec = json.load(open(spec_path))

lines = text.split("\n")
# locate the module body: first line after `defmodule ... do` .. last `end`
start = next(i for i, l in enumerate(lines) if l.startswith("defmodule "))
end_ = max(i for i, l in enumerate(lines) if l == "end")
head, body, tail = lines[: start + 1], lines[start + 1 : end_], lines[end_:]

# split body into chunks: a chunk starts at a def/defp (plus preceding blank/doc/attr lines
# are attached to the *previous* chunk's trailing blank handling; keep it simple)
chunks, cur, cur_name = [], [], None
for l in body:
    m = re.match(r"^  defp? (\w+)[(\s,]", l) or re.match(r"^  defp? (\w+)$", l)
    if m and m.group(1) != cur_name:
        if cur:
            chunks.append((cur_name, cur))
        cur, cur_name = [], m.group(1)
    cur.append(l)
if cur:
    chunks.append((cur_name, cur))

def trim(ls):
    while ls and ls[-1] == "":
        ls.pop()
    return ls

taken = {}
for mv in spec["moves"]:
    for f in mv["functions"]:
        assert f not in taken, f
        taken[f] = mv["module"]
remaining = []
out = {mv["module"]: [] for mv in spec["moves"]}
for name, ch in chunks:
    if name is None:
        continue  # preamble (imports, aliases, attributes): kept by `preamble` below
    if name in taken:
        out[taken[name]].append("\n".join(trim(list(ch))))
    else:
        remaining.append("\n".join(trim(list(ch))))
missing = set(taken) - {n for n, _ in chunks}
assert not missing, missing
for mv in spec["moves"]:
    body_txt = "\n\n".join(out[mv["module"]])
    doc = mv["doc"].strip()
    if mv.get("append"):  # add the functions to an existing module (before its final `end`)
        old = open(mv["path"]).read().rstrip()
        assert old.endswith("\nend")
        open(mv["path"], "w").write(old[: -len("end")].rstrip() + "\n\n" + body_txt + "\nend\n")
        continue
    open(mv["path"], "w").write(
        f'defmodule {mv["module"]} do\n  @moduledoc """\n  {doc}\n  """\n\n{mv["header"].rstrip()}\n\n{body_txt}\nend\n'
    )
pre = "\n".join(l for l in head[1:]) if False else ""
first = []
# keep everything before the first function chunk (imports, aliases, attrs) as preamble
pre_end = next(i for i, l in enumerate(body) if re.match(r"^  defp? ", l))
preamble = "\n".join(body[:pre_end]).rstrip()
new_src = "\n".join(head) + "\n" + preamble + "\n\n" + "\n\n".join(remaining) + "\nend\n"
open(src_path, "w").write(new_src)
