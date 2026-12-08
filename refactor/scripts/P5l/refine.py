#!/usr/bin/env python3 -I
"""P5l: second-pass moves found by running the moved tests.
- model_acceptance_fixture_test needs events + orbit_data validation providers: orbital_optimization -> orbital_studies.
- c5b_schema / pilot_equivalence resolve nested contracts owned by orbital_replanning: orbital_campaign -> orbital_replanning (pilot/campaign equivalence then -> orbital_bench, see below).
Run after move.py; then `mix format` in the receivers."""
import pathlib, subprocess
root = pathlib.Path(__file__).resolve().parents[3]
pk = root/'packages'
MOVES = [
 ('orbital_optimization/test/orbital/optimization/validation/model_acceptance_fixture_test.exs',
  'orbital_studies/test/orbital/studies/validation/model_acceptance_fixture_test.exs', 'Orbital.Optimization.Validation.', 'Orbital.Studies.Validation.'),
 ('orbital_campaign/test/orbital/campaign/artifact_spec/c5b_schema_test.exs',
  'orbital_replanning/test/orbital/replanning/artifact_spec/c5b_schema_test.exs', 'Orbital.Campaign.ArtifactSpec.', 'Orbital.Replanning.ArtifactSpec.'),
 ('orbital_campaign/test/orbital/campaign/artifact_spec/pilot_equivalence_test.exs',
  'orbital_replanning/test/orbital/replanning/artifact_spec/pilot_equivalence_test.exs', 'Orbital.Campaign.ArtifactSpec.', 'Orbital.Replanning.ArtifactSpec.'),
# the nested model_acceptance_report.v1 spec embeds one `allOf` branch per registered model record, so these
# equivalence tests need every model-validation provider (including orbital_propagators_nx): orbital_bench.
 ('orbital_replanning/test/orbital/replanning/artifact_spec/campaign_equivalence_test.exs',
  'orbital_bench/test/orbital/bench/artifact_spec/campaign_equivalence_test.exs', 'Orbital.Replanning.ArtifactSpec.', 'Orbital.Bench.ArtifactSpec.'),
 ('orbital_replanning/test/orbital/replanning/artifact_spec/pilot_equivalence_test.exs',
  'orbital_bench/test/orbital/bench/artifact_spec/pilot_equivalence_test.exs', 'Orbital.Replanning.ArtifactSpec.', 'Orbital.Bench.ArtifactSpec.'),
]
for src, dst, a, b in MOVES:
    d = pk/dst; d.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['git', '-C', str(root), 'mv', str(pk/src), str(d)], check=True)
    t = d.read_text()
    t = t.replace('defmodule ' + a, 'defmodule ' + b, 1)
    d.write_text(t)
# equivalence recordings named by the two tests moved to orbital_bench follow them
import re
b = pk/'orbital_bench/test/fixtures/equivalence'; b.mkdir(parents=True, exist_ok=True)
names = set()
for f in ('campaign_equivalence_test.exs', 'pilot_equivalence_test.exs'):
    names |= set(re.findall(r'"([a-z0-9_]+\.v\d+)"', (pk/'orbital_bench/test/orbital/bench/artifact_spec'/f).read_text()))
others = ''.join(p.read_text() for q in ('orbital_campaign', 'orbital_replanning') for p in (pk/q/'test').rglob('*_equivalence_test.exs'))
for n in sorted(names):
    for q in ('orbital_campaign', 'orbital_replanning'):
        for src in sorted((pk/q/'test/fixtures/equivalence').glob(n + '.*')):
            if ('"%s"' % n) in others: continue
            subprocess.run(['git', '-C', str(root), 'mv', str(src), str(b/src.name)], check=True)
# contact_allocation_report.v2 is recorded for both the c5c test (campaign) and the pilot test (bench): copy
import shutil
shutil.copy(pk/'orbital_campaign/test/fixtures/equivalence/contact_allocation_report.v2.json', b/'contact_allocation_report.v2.json')
# validation_policy_contracts asserts the whole-registry contract count (128): orbital_replanning -> orbital_bench
d = pk/'orbital_bench/test/orbital/bench/schema'; d.mkdir(parents=True, exist_ok=True)
subprocess.run(['git', '-C', str(root), 'mv', str(pk/'orbital_replanning/test/orbital/replanning/schema/validation_policy_contracts_test.exs'), str(d/'validation_policy_contracts_test.exs')], check=True)
t = (d/'validation_policy_contracts_test.exs').read_text().replace('Orbital.Replanning.Schema.ValidationPolicyContractsTest', 'Orbital.Bench.Schema.ValidationPolicyContractsTest', 1)
(d/'validation_policy_contracts_test.exs').write_text(t)
