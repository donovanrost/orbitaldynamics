"""P5a text rewrite shared by classify.py and move.py (a pure function of the source text).

Retargets the top package's `Schema` test helpers to the artifact catalogue:
  Schema.validate_artifact(..)                    -> Orbital.Artifact.Catalog.validate(..)
  Schema.identity_policy()["stable_id_pattern"]   -> Orbital.Artifact.StableIdValidation.pattern()
  Schema.json_schema(name)                        -> Orbital.Artifact.JsonExport.json_schema(name)
  Schema.contract(name)                           -> Map.fetch(Orbital.Artifact.Catalog.contracts(), name)
Everything else (bundle, lint_file, validation_report, capabilities, whole-registry
`contracts()`, compatibility/identity policy) is a top-package job and stays on `Schema`.
"""
import re
SCHEMA_ALIAS = re.compile(r'^\s*alias OrbitalDynamics\.Schema\s*$', re.M)
ARGS = r'((?:[^()]|\((?:[^()]|\([^()]*\))*\))*)'
def _has_alias(s):
    return bool(SCHEMA_ALIAS.search(s) or re.search(r'alias OrbitalDynamics\.\{[^}]*\bSchema\b[^.]', s))
def rewrite(s):
    s = s.replace('OrbitalDynamics.run_study(', 'Orbital.Studies.Runner.run(')
    s = s.replace('OrbitalDynamics.validate_artifact(', 'Orbital.Artifact.Catalog.validate(')
    s = s.replace('OrbitalDynamics.Schema.validate_artifact(', 'Orbital.Artifact.Catalog.validate(')
    s = s.replace('OrbitalDynamics.Schema.identity_policy()["stable_id_pattern"]', 'Orbital.Artifact.StableIdValidation.pattern()')
    s = re.sub(r'OrbitalDynamics\.Schema\.json_schema\(', 'Orbital.Artifact.JsonExport.json_schema(', s)
    s = re.sub(r'OrbitalDynamics\.Schema\.contract\(' + ARGS + r'\)', r'Map.fetch(Orbital.Artifact.Catalog.contracts(), \1)', s)
    if _has_alias(s):
        s = re.sub(r'(?<![\w.])Schema\.validate_artifact\(', 'Orbital.Artifact.Catalog.validate(', s)
        s = re.sub(r'(?<![\w.])Schema\.identity_policy\(\)\["stable_id_pattern"\]', 'Orbital.Artifact.StableIdValidation.pattern()', s)
        s = re.sub(r'(?<![\w.])Schema\.json_schema\(', 'Orbital.Artifact.JsonExport.json_schema(', s)
        s = re.sub(r'(?<![\w.])Schema\.contract\(' + ARGS + r'\)', r'Map.fetch(Orbital.Artifact.Catalog.contracts(), \1)', s)
    return s
def drop_unused_schema_alias(s):
    uses = len(re.findall(r'(?<![\w.])Schema\b', s))
    if SCHEMA_ALIAS.search(s) and uses == 0:
        s = SCHEMA_ALIAS.sub('', s, count=1)
    def grp(mm):
        names = [n.strip() for n in mm.group(1).split(',') if n.strip()]
        if 'Schema' in names and len(re.findall(r'(?<![\w.])Schema\b', s)) == 1:
            names.remove('Schema')
            return '  alias OrbitalDynamics.{' + ', '.join(names) + '}' if names else ''
        return mm.group(0)
    return re.sub(r'^  alias OrbitalDynamics\.\{([^}]*)\}$', grp, s, flags=re.M)
