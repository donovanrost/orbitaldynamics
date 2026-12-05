"""Helpers to read an Elixir map literal of `"key" => expr` entries (D2f)."""
import re


def find_matching(src, start):
    """Index of the bracket closing the one at src[start]; skips strings and ~w sigils."""
    pairs = {"{": "}", "[": "]", "(": ")"}
    stack = []
    i = start
    while i < len(src):
        c = src[i]
        if c == '"':
            i += 1
            while src[i] != '"':
                if src[i] == "\\":
                    i += 1
                elif src[i] == "#" and src[i + 1] == "{":
                    i = find_matching(src, i + 1)
                i += 1
        elif c in pairs:
            stack.append(pairs[c])
        elif c in ")]}":
            if stack.pop() != c:
                raise ValueError("mismatch at %d" % i)
            if not stack:
                return i
        i += 1
    raise ValueError("unterminated")


def split_top(body):
    """Split a map body at top-level commas."""
    parts, depth, cur, i = [], 0, [], 0
    while i < len(body):
        c = body[i]
        if c == '"':
            j = i + 1
            while body[j] != '"':
                if body[j] == "\\":
                    j += 1
                elif body[j] == "#" and body[j + 1] == "{":
                    j = find_matching(body, j + 1)
                j += 1
            cur.append(body[i : j + 1])
            i = j + 1
            continue
        if c in "{[(":
            depth += 1
        elif c in "}])":
            depth -= 1
        if c == "," and depth == 0:
            parts.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
        i += 1
    last = "".join(cur).strip()
    if last:
        parts.append(last)
    return parts


ENTRY = re.compile(r'^"([^"]+)"\s*=>\s*(.*)$', re.S)


def entries(body):
    out = []
    for p in split_top(body):
        m = ENTRY.match(p)
        out.append((m.group(1), " ".join(m.group(2).split())) if m else (None, p))
    return out
