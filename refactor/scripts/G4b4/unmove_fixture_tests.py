#!/usr/bin/env python3 -I
"""G4b4: return moved tests that read the shared study_results/ fixtures (missed by the classifier's
literal-path regex; they use a study_result_fixture/1 helper) to orbital_dynamics (DEC-G4b3-2)."""
import pathlib, re, subprocess
root = pathlib.Path(__file__).resolve().parents[3]; pk = root/'packages'
FILES = {
 'orbital_replanning': [f'test/orbital_dynamics/operator_review/{n}_test.exs' for n in (
   'candidate_refresh_operational_readiness','candidate_refresh_quality_gate','link_capacity',
   'candidate_refresh_contact_contention_resolution','candidate_refresh_station_reservation',
   'candidate_refresh_station_calendar','candidate_refresh_provider_counteroffer')],
}
for pkg, files in FILES.items():
    rf = root/f'refactor/renames/{pkg}.exs'; txt = rf.read_text()
    for f in files:
        src = pk/pkg/f; dst = pk/'orbital_dynamics'/f
        mods = re.findall(r'^defmodule\s+([\w.]+)', src.read_text(), re.M)
        subprocess.run(['git','-C',str(root),'mv',str(src),str(dst)],check=True)
        for m in mods:
            txt = re.sub(r'^  \{"' + re.escape(m) + r'", "[^"]*"\},?\n', '', txt, flags=re.M)
    txt = re.sub(r',\n\]', '\n]', txt)
    rf.write_text(txt)
