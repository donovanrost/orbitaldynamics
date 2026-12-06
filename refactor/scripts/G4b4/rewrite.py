#!/usr/bin/env python3 -I
"""G4b3 text rewrite shared by classify.py and move.py (pure function of the source text)."""
import re, sys, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import facade_targets
TARGETS = facade_targets.load()
FC = re.compile(r'OrbitalDynamics\.FacadeCompat\.(\w+[!?]?)\(')
def _fc(m):
    t = TARGETS.get(m.group(1))
    return f'{t[0]}.{t[1]}(' if t else m.group(0)
SCHEMA_ALIAS = re.compile(r'^\s*alias OrbitalDynamics\.Schema\s*$', re.M)
def rewrite(s):
    manual = sorted({f for f in FC.findall(s) if TARGETS.get(f) is None})
    s = FC.sub(_fc, s)
    s = s.replace('OrbitalDynamics.run_study(', 'Orbital.Studies.Runner.run(')
    s = s.replace('OrbitalDynamics.validate_artifact(', 'Orbital.Artifact.Catalog.validate(')
    s = s.replace('OrbitalDynamics.Schema.validate_artifact(', 'Orbital.Artifact.Catalog.validate(')
    if SCHEMA_ALIAS.search(s) or re.search(r'alias OrbitalDynamics\.\{[^}]*\bSchema\b', s):
        s = re.sub(r'(?<![\w.])Schema\.validate_artifact\(', 'Orbital.Artifact.Catalog.validate(', s)
    return s, manual
def drop_unused_schema_alias(s):
    body_uses = len(re.findall(r'(?<![\w.])Schema\b', s))
    m = SCHEMA_ALIAS.findall(s)
    if m and body_uses == 0:
        s = SCHEMA_ALIAS.sub('', s, count=1)
    # group alias
    def grp(mm):
        names = [n.strip() for n in mm.group(1).split(',') if n.strip()]
        if 'Schema' in names and len(re.findall(r'(?<![\w.])Schema\b', s)) == 1:
            names.remove('Schema')
            if not names: return ''
            return '  alias OrbitalDynamics.{' + ', '.join(names) + '}'
        return mm.group(0)
    s = re.sub(r'^  alias OrbitalDynamics\.\{([^}]*)\}$', grp, s, flags=re.M)
    return s
