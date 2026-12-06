#!/usr/bin/env python3 -I
"""G4b4: move classified tests into their packages (git mv + rewrite), retarget stay-tests in place,
move shared test support, record test modules in renames maps. Run after classify.py. Idempotent
only on a clean tree (it git-mv's)."""
import json, re, pathlib, subprocess, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import rewrite as RW
root = pathlib.Path(__file__).resolve().parents[3]
pk = root/'packages'
dyn = pk/'orbital_dynamics'
res = json.load(open(root/'refactor/scripts/G4b4/classification.json'))
MINE = {'orbital_campaign', 'orbital_replanning', 'orbital_review', 'orbital_campaign_evidence', 'orbital_cadence'}
def git(*a): subprocess.run(['git', '-C', str(root), *a], check=True)
REQ = re.compile(r'^\s*Code\.require_file\("(?:\.\./campaign_planner/)?(?:local_search_)?support\.exs", __DIR__\)\n', re.M)
# 1. shared support (design: lowest package; higher packages and dynamics add the sibling dir to elixirc_paths(:test))
SUPPORT = {
 'test/support/campaign_planner/local_search_support.ex': 'orbital_campaign',
 'test/support/campaign_planner/strategy_recommendation_pressure_events_fixture.ex': 'orbital_replanning',
 'test/support/campaign_planner/strategy_recommendation_pressure_expected_handoff_fixture.ex': 'orbital_replanning',
 'test/support/candidate_refresh/source_report_input_provenance_fixture.ex': 'orbital_campaign',
 'test/support/campaign_planner/test_support.ex': 'orbital_replanning',
 'test/support/campaign_planner/contact_allocation_pressure_fixtures.ex': 'orbital_replanning',
}
for rel, p in SUPPORT.items():
    dst = pk/p/rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    if (dyn/rel).exists():
        git('mv', str(dyn/rel), str(dst))
        dst.write_text(RW.drop_unused_schema_alias(RW.rewrite(dst.read_text())[0]))
# 2. tests
PFX = {
 'orbital_campaign': [('OrbitalDynamics.CandidateRefresh', 'Orbital.Campaign.CandidateRefresh'), ('OrbitalDynamics.CampaignPlanner', 'Orbital.Campaign.Planner'), ('OrbitalDynamics', 'Orbital.Campaign')],
 'orbital_replanning': [('OrbitalDynamics.CampaignPlanner', 'Orbital.Replanning'), ('OrbitalDynamics', 'Orbital.Replanning')],
 'orbital_review': [('OrbitalDynamics.OperatorReview', 'Orbital.Review.OperatorReview'), ('OrbitalDynamics', 'Orbital.Review')],
 'orbital_campaign_evidence': [('OrbitalDynamics.CampaignPlanner', 'Orbital.CampaignEvidence'), ('OrbitalDynamics', 'Orbital.CampaignEvidence')],
 'orbital_cadence': [('OrbitalDynamics', 'Orbital.Cadence')],
}
renames = {p: [] for p in MINE}
moved = {p: [] for p in MINE}; retargeted = []
mod_re = re.compile(r'^defmodule\s+([A-Z][\w.]*)', re.M)
for rel, d in sorted(res.items()):
    src = dyn/'test'/rel
    s = src.read_text()
    new, manual = RW.rewrite(s)
    new = RW.drop_unused_schema_alias(new)
    dest = d['dest']
    if dest in MINE:
        new = REQ.sub('', new)
        dst = pk/dest/'test'/rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        git('mv', str(src), str(dst))
        dst.write_text(new)
        moved[dest].append(rel)
        for m in mod_re.findall(new):
            for a, b in PFX[dest]:
                if m == a or m.startswith(a + '.'):
                    renames[dest].append((m, b + m[len(a):])); break
    elif dest.startswith('STAY') or dest.startswith('INCOMPARABLE') or dest in ('other:orbital_evidence', 'other:none'):
        needed = set(d['needed'])
        mine = bool(needed & MINE) or dest.startswith('other:') or any(x in SUPPORT for x in d['support'])
        if mine and new != s:
            src.write_text(new); retargeted.append(rel)
# renames maps
for p, lst in renames.items():
    f = root/f'refactor/renames/{p}.exs'
    t = f.read_text().rstrip()
    assert t.endswith(']')
    body = t[:-1].rstrip()
    add = ''.join(f'  {{"{a}", "{b}"}},\n' for a, b in sorted(set(lst)))
    # last entry has no trailing comma: add one
    if not body.endswith(','): body += ','
    f.write_text(body + '\n' + add.rstrip(',\n') + '\n]\n')
json.dump({'moved': moved, 'retargeted': retargeted}, open(root/'refactor/scripts/G4b4/moved.json', 'w'), indent=1)
print({p: len(v) for p, v in moved.items()}, 'retargeted', len(retargeted))
