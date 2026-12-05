"""Shared parsing helpers for the A2 helper-replacement script (python3 -I)."""
import re

NAMES = ("encode_value encode_key stringify_keys compact_map numeric_or_nil numeric_value "
         "first_number stable_id_or_nil stable_id? maybe_put").split()

HEAD = re.compile(r"^(\s*)(defp?) ([a-z_][\w]*[?!]?)\(")


def arity(line, start):
    depth = 0; n = 0; seen = False
    for ch in line[start:]:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth == 0:
                return n + 1 if seen else 0
        elif ch == "," and depth == 1:
            n += 1
        elif depth >= 1 and not ch.isspace():
            seen = True
    return n + 1 if seen else 0  # header continues past the line; rarely hit


def clauses(text):
    """Return list of dicts: name, arity, kind, start, end (line idx, end exclusive), text."""
    L = text.split("\n"); out = []; i = 0
    while i < len(L):
        m = HEAD.match(L[i])
        if m:
            ind = len(m.group(1)); j = i + 1
            while j < len(L) and (L[j].strip() == "" or len(L[j]) - len(L[j].lstrip()) > ind or
                                  (len(L[j]) - len(L[j].lstrip()) == ind and L[j].strip() == "end")):
                j += 1
            k = j
            while L[k - 1].strip() == "":
                k -= 1
            out.append(dict(name=m.group(3), arity=arity(L[i], m.end() - 1), kind=m.group(2),
                            start=i, end=k, text="\n".join(L[i:k]), indent=ind))
            i = j
        else:
            i += 1
    return out


def norm(t):
    t = re.sub(r"\bdefp\b", "def", t)
    t = re.sub(r"\s+", " ", t).strip()
    t = re.sub(r"\b_[a-z_]\w*", "_", t)
    return t
