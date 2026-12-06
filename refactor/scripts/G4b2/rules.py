"""Derive per-(name, arity) rewrite rules for the non-direct FacadeCompat functions
from the shim's own source (refactor/scripts/G4b2 helper)."""
import re, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
fc = (root/'packages/orbital_dynamics/test/support/facade_compat.ex').read_text()
aliases = {}
for m in re.finditer(r'^\s*alias\s+([\w.]+)(?:,\s*as:\s*(\w+))?', fc, re.M):
    aliases[m.group(2) or m.group(1).split('.')[-1]] = m.group(1)

def split_top(s):
    out, d, cur = [], 0, ''
    for c in s:
        if c in '([{': d += 1
        if c in ')]}': d -= 1
        if c == ',' and d == 0: out.append(cur.strip()); cur = ''
        else: cur += c
    if cur.strip(): out.append(cur.strip())
    return out

defs = []  # (name, [argnames], default_count, guard, body)
blocks = re.split(r'\n(?=  def )', fc)
for b in blocks:
    m = re.match(r'  def (\w+[!?]?)\((.*?)\)(\s+when .*?)?(?:,\s*do:\s*(.*)|\s+do\n(.*?)\n  end\s*$)', b, re.S)
    if not m: continue
    name, args, guard, inline, body = m.groups()
    body = (inline or body or '').strip()
    a = split_top(args)
    defs.append((name, a, guard, body))

OVERRIDE = {
    # facade clause (candidates, summaries) -> summary/3 with default opts; all other arity-2 uses are (report, opts)
    ('resource_filter_summary', 2): ('fwd', 'Orbital.Resources.ResourceFilter', 'summary', ', []'),
}
for _n in ('contact_allocation_summary', 'contact_allocation_station_pressure_summary',
           'contact_allocation_reservation_conflict_summary',
           'contact_allocation_provider_reservation_request_summary',
           'contact_allocation_capacity_pack_summary'):
    pass

def rule(name, arity, seen=()):
    if (name, arity) in OVERRIDE: return OVERRIDE[(name, arity)]
    cands = []
    for n, a, g, body in defs:
        if n != name: continue
        req = [x for x in a if '\\\\' not in x]
        for k in range(len(req), len(a) + 1):
            if k == arity: cands.append((a, g, body))
    if len(cands) != 1: return ('MANUAL', f'{len(cands)} clauses')
    a, g, body = cands[0]
    names = [re.sub(r'\s*\\\\.*', '', x) for x in a][:arity]
    body = ' '.join(body.split())
    # direct forward: Alias.fun(names...) [, []]
    m = re.fullmatch(r'([\w.]+)\.(\w+[!?]?)\((.*)\)', body)
    if m and m.group(1).split('.')[0] in aliases:
        mod = aliases[m.group(1).split('.')[0]] + ''.join('.' + p for p in m.group(1).split('.')[1:])
        args = split_top(m.group(3))
        if args == names: return ('fwd', mod, m.group(2), '')
        if args == names + ['[]']: return ('fwd', mod, m.group(2), ', []')
        full = [re.sub(r'\s*\\.*', '', x) for x in a]
        if args == full and len(full) > arity: return ('fwd', mod, m.group(2), '')   # trailing default args
        return ('MANUAL', 'args differ: ' + body)
    # delegate to another facade function
    m = re.fullmatch(r'(\w+[!?]?)\((.*)\)', body)
    if m and split_top(m.group(2)) == names and m.group(1) not in seen:
        return rule(m.group(1), arity, seen + (name,))
    # pipeline: first |> Activity.from_map!() |> Activity.fn(rest)
    m = re.fullmatch(r'(\w+) \|> ([\w.]+)\.from_map!\(\) \|> ([\w.]+)\.(\w+[!?]?)\((.*)\)', body)
    if m and m.group(1) == names[0] and aliases.get(m.group(2)) and m.group(2) == m.group(3):
        rest = split_top(m.group(5))
        if rest == names[1:]:
            return ('pipe_from_map', aliases[m.group(2)], m.group(4), '')
    return ('MANUAL', 'body: ' + body)

OVERRIDE.update({
    ('contact_allocation_summary', 2): ('fwd', 'Orbital.Contacts.ContactPlanning.ContactAllocation', 'summary', ''),
    ('contact_allocation_station_pressure_summary', 2): ('fwd', 'Orbital.Contacts.ContactPlanning.ContactAllocation', 'station_pressure_summary', ''),
    ('contact_allocation_reservation_conflict_summary', 2): ('fwd', 'Orbital.Contacts.ContactPlanning.ContactAllocation', 'reservation_conflict_summary', ''),
    ('contact_allocation_provider_reservation_request_summary', 2): ('fwd', 'Orbital.Contacts.ContactPlanning.ContactAllocation', 'provider_reservation_request_summary', ''),
    ('contact_allocation_capacity_pack_summary', 2): ('fwd', 'Orbital.Contacts.ContactPlanning.ContactAllocation', 'capacity_pack_summary', ''),
})
