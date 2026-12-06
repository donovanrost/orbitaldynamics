#!/usr/bin/env python3
"""BF5c: update the hand-written `evidence` prose of orbital_evidence reference fixtures to current module names."""
import glob, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
A = "Orbital.Activity.Timeline"
T = "Orbital.Timeline"
SC = "Orbital.Contacts.GroundNetwork.StationCalendar"
R = [
    ("OrbitalDynamics.Validation.verify_reference_fixture/2", "Orbital.Evidence.verify_reference_fixture/2"),
    ("OrbitalDynamics.Environment.", "Orbital.Astro.Environment."),
    ("OrbitalDynamics.Timeline.transition_application_report/3", f"{T}.Transitions.TransitionApplication.transition_application_report/3"),
    ("OrbitalDynamics.Timeline.transition_application_summary/3", f"{T}.Transitions.TransitionApplication.transition_application_summary/3"),
    ("OrbitalDynamics.timeline_transition_application_summary/3", f"{T}.Transitions.TransitionApplication.transition_application_summary/3"),
    ("OrbitalDynamics.timeline_transition_application_report/3", f"{T}.Transitions.TransitionApplication.transition_application_report/3"),
    ("OrbitalDynamics.Timeline.publication_summary/2", f"{T}.Publication.publication_summary/2"),
    ("OrbitalDynamics.Timeline.preservation_report/2", f"{A}.Preservation.preservation_report/2"),
    ("OrbitalDynamics.timeline_preservation_status/1", f"{A}.Preservation.preservation_status/1"),
    ("OrbitalDynamics.Timeline.integrity_report/2", f"{A}.Integrity.integrity_report/2"),
    ("OrbitalDynamics.Timeline.diff_summary/3", f"{T}.Transitions.Diff.diff_summary/3"),
    ("OrbitalDynamics.Timeline.dependency_impact_summary/2", f"{T}.Transitions.Diff.dependency_impact_summary/2"),
    ("OrbitalDynamics.TimelineFeedback.activity_state/3", f"{T}.Feedback.activity_state/3"),
    ("OrbitalDynamics.Timeline.", f"{A}.ActivityState."),
    ("OrbitalDynamics.Communications.StationCalendar.", f"{SC}."),
    ("OrbitalDynamics.Propagators.", "Orbital.Astro.Propagators."),
    ("OrbitalDynamics.EventDetectors.", "Orbital.Events.EventDetectors."),
    ("OrbitalDynamics.resource_state_trace/3", "Orbital.Resources.ResourceStateTrace.trace/3"),
    ("OrbitalDynamics.downlink_link_budget/2", "Orbital.Link.DownlinkLinkBudget.build/2"),
    ("OrbitalDynamics.certified_local_search/4", "Orbital.Optimization.LocalSearchCertificate"),
    ("OrbitalDynamics.CandidateRefresh.run/2", "Orbital.Campaign.CandidateRefresh.run/2"),
    ("OrbitalDynamics.campaign_plan_with_local_search/2", "Orbital.Campaign.Planner.build_with_local_search/2"),
    ("OrbitalDynamics.AuthorityContext.new!/1", "Orbital.Governance.AuthorityContext.new!/1"),
    ("OrbitalDynamics.atmospheric_drag_acceleration/4", "Orbital.Astro.ForceModels.AtmosphericDrag"),
    ("OrbitalDynamics.analyze_study/2", "Orbital.Studies.Study"),
]
for f in glob.glob(str(root / "packages/orbital_evidence/priv/reference_fixtures/*.json")):
    p = pathlib.Path(f); s = p.read_text(); o = s
    for a, b in R: s = s.replace(a, b)
    if s != o: p.write_text(s)
