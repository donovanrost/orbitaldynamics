#!/usr/bin/env python3
"""F7: move orbital_planning tests and fixtures to their packages."""
import os, re, subprocess, json
PL="packages/orbital_planning/test"
def mv(s,d):
    os.makedirs(os.path.dirname(d),exist_ok=True); subprocess.check_call(["git","mv",s,d])
OWN = {"activity":["activity_template.v1","planned_activity.v1"],
 "governance":["approval_requirement.v1","authority_context.v1","maneuver_recommendation.v1","maneuver_review_report.v1","policy_decision.v1"]}
RES = ["resource_filter_report.v1","resource_filter_summary.v1","resource_projection_flow_summary.v1","resource_projection_report.v1","resource_state_trace.v1","resource_summary.v1","subsystem_model_capability.v1"]
allc = {f[:-5] for f in os.listdir(f"{PL}/fixtures/base_artifacts")}
OWN["timeline"] = sorted(allc - set(OWN["activity"]) - set(OWN["governance"]))
PK={"activity":"orbital_activity","governance":"orbital_governance","timeline":"orbital_timeline","resources":"orbital_resources","contacts":"orbital_contacts"}
src=open(f"{PL}/orbital_dynamics/artifact_specs/planning_artifact_specs_test.exs").read()
# split @specs map entries
head, rest = src.split("  @specs %{\n")
body, tail = rest.split("\n  }\n",1)
# entries: key => value possibly multi-line; split on lines starting with 4 spaces + quote
ents=[]; cur=None
for line in body.split("\n"):
    if re.match(r'    "[a-z_0-9.]+" =>',line):
        cur=[line]; ents.append(cur)
    else: cur.append(line)
ents=[("\n".join(e)) for e in ents]
for pkg,names in OWN.items():
    sel=[e for e in ents if re.match(r'    "([a-z_0-9.]+)"',e).group(1) in names]
    assert sel,(pkg)
    mod={"activity":"Activity","governance":"Governance","timeline":"Timeline"}[pkg]
    t=head.replace("OrbitalDynamics.PlanningArtifactSpecsTest",f"OrbitalDynamics.{mod}ArtifactSpecsTest")
    t=t.replace("Contract tests of the timeline, policy, authority, activity and maneuver-review specs (C5b)",f"Contract tests of the {pkg} specs (C5b, split by F7)")
    out=t+"  @specs %{\n"+",\n".join(sel)+"\n  }\n"+tail
    d=f"packages/{PK[pkg]}/test/orbital_dynamics/artifact_specs/{pkg}_artifact_specs_test.exs"
    os.makedirs(os.path.dirname(d),exist_ok=True); open(d,"w").write(out)
    for n in names:
        mv(f"{PL}/fixtures/base_artifacts/{n}.json",f"packages/{PK[pkg]}/test/fixtures/base_artifacts/{n}.json")
        mv(f"{PL}/fixtures/equivalence/{n}.json",f"packages/{PK[pkg]}/test/fixtures/equivalence/{n}.json")
subprocess.check_call(["git","rm","-q","-f",f"{PL}/orbital_dynamics/artifact_specs/planning_artifact_specs_test.exs"])
for n in RES: mv(f"{PL}/fixtures/equivalence/{n}.json",f"packages/orbital_resources/test/fixtures/equivalence/{n}.json")
for n in ("resource_artifacts.json","resource_state_traces.json"):
    mv(f"{PL}/fixtures/study_results/{n}",f"packages/orbital_resources/test/fixtures/study_results/{n}")
mv(f"{PL}/orbital_dynamics/resource_contracts_equivalence_test.exs","packages/orbital_resources/test/orbital_dynamics/resource_contracts_equivalence_test.exs")
mv(f"{PL}/orbital_dynamics/activity/facets_test.exs","packages/orbital_activity/test/orbital_dynamics/activity/facets_test.exs")
mv(f"{PL}/orbital_dynamics/policy/policy_bundle_spec_test.exs","packages/orbital_governance/test/orbital_dynamics/policy/policy_bundle_spec_test.exs")
mv(f"{PL}/orbital_dynamics/mission_analysis/scheduling/command_delivery_test.exs","packages/orbital_contacts/test/orbital_dynamics/mission_analysis/scheduling/command_delivery_test.exs")
