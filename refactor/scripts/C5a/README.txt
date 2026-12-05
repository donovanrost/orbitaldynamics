C5a tooling
- artifacts.tsv: contract, spec module, old module path at the bootstrap commit, old module, fixture package.
- record.sh <contract> [write]: replays the old validator (restored from git, renamed Legacy.*) and the spec over the equivalence corpus; `write` stores the snapshot (and base artifacts) in the package's test/fixtures/equivalence.
- remove_registry.py: deletes registry entries and validate_contract clauses from a registry module.
