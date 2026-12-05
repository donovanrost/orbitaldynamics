"""Tiny helpers for C5c edits: remove a block between exact markers, replace text."""
import re, sys

def read(p): return open(p).read()
def write(p, s): open(p, 'w').write(s)

def sub(p, old, new='', count=1):
    s = read(p)
    if old not in s:
        raise SystemExit("MISSING in %s: %r" % (p, old[:80]))
    write(p, s.replace(old, new, count))

def remove_clause(p, start_marker, end_marker='\n  end\n\n'):
    """Removes from start_marker through the first end_marker after it."""
    s = read(p)
    i = s.index(start_marker)
    j = s.index(end_marker, i) + len(end_marker)
    write(p, s[:i] + s[j:])
