"""Split an Elixir module into function groups (consecutive clauses of one name/arity)."""
import re
HEAD = re.compile(r"^  (defp?|defmacrop?) (\w+[?!]?)")

def groups(src):
    lines = src.split("\n")
    # clause starts: lines matching HEAD at indent 2; a clause extends until the next
    # top-level construct (def/defp/@/alias/blank-then-def) i.e. next line at indent 2 that starts a def or attr
    starts = [i for i, l in enumerate(lines) if HEAD.match(l)]
    out = []
    for n, s in enumerate(starts):
        e = starts[n + 1] if n + 1 < len(starts) else None
        if e is None:
            # last clause ends at final "end" of module
            e = len(lines) - 1
            while e > s and lines[e].strip() != "end":
                e -= 1
        body = lines[s:e]
        # trim trailing blank lines and comments/attrs preceding next clause
        while body and (body[-1].strip() == "" or body[-1].lstrip().startswith("#")):
            body.pop()
        out.append((HEAD.match(lines[s]).group(2), s, s + len(body), "\n".join(body)))
    return out
