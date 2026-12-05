#!/usr/bin/env python3 -I
"""A1: replace module-name strings in artifacts, fixtures and tests by declared identifiers.

Only exact quoted string literals are replaced (`"Old"` or `"Elixir.Old"` -> `"new"`), in tracked
text files under packages/ and apps/. Idempotent. Run from the repository root.
"""
import subprocess, sys

P = "OrbitalDynamics."
TABLE = {
    # planner / model identifiers (artifact `planner` fields)
    "CampaignPlanner.V1": "campaign_planner.v1",
    "CampaignPlanner.V2": "campaign_planner.v2",
    "CampaignPlanner.V3": "campaign_planner.v3",
    "CandidateRefresh.V1": "candidate_refresh.v1",
    "OperationalReadiness.V1": "operational_readiness.v1",
    # propagators (c:Propagator.id/0)
    "Propagators.TwoBody": "two_body",
    "Propagators.TwoBodyDrag": "two_body_drag",
    "Propagators.TwoBodyNx": "two_body_nx",
    "Propagators.TwoBodyNxCompiled": "two_body_nx_compiled",
    "Propagators.TwoBodyExlaCpu": "two_body_exla_cpu",
    "Propagators.J2": "j2",
    "Propagators.J2Drag": "j2_drag",
    "Propagators.J2ExlaCpu": "j2_exla_cpu",
    # environment providers (c:Provider.id/0)
    "Environment.ConstantEarthRotationProvider": "constant_earth_rotation_provider",
    "Environment.ExponentialAtmosphereProvider": "exponential_atmosphere_provider",
    "Environment.TabularEarthOrientationProvider": "tabular_earth_orientation_provider",
    "Environment.FixedSunProvider": "fixed_sun_provider",
    "Environment.CampaignEnvironmentProvider": "campaign_environment_provider",
    # event detectors (c:EventDetector.id/0)
    "EventDetectors.AccessWindows": "access_windows",
    "EventDetectors.Eclipses": "eclipses",
    "EventDetectors.GroundTrackCrossings": "ground_track_crossings",
    "EventDetectors.TargetVisibility": "target_visibility",
    "ForceModels.AtmosphericDrag": "atmospheric_drag",
    "Events.Products": "events.products",
    "EventSearch": "event_search",
    # mission analysis plugins
    "MissionAnalysis.Resource.Generation.Declared": "mission_analysis.resource_generation.declared",
    "MissionAnalysis.Resource.Generation.SolarArray": "mission_analysis.resource_generation.solar_array",
    "MissionAnalysis.Resource.Battery": "mission_analysis.resource.battery",
    "MissionAnalysis.Scheduling.Greedy": "mission_analysis.scheduling.greedy",
    "MissionAnalysis.Scheduling.Reassignment": "mission_analysis.scheduling.reassignment",
    "MissionAnalysis.Scheduling.Replacement": "mission_analysis.scheduling.replacement",
    "MissionAnalysis.Path.Checks.Angular": "mission_analysis.path_check.angular",
    "MissionAnalysis.Models.FixedAttitude": "mission_analysis.model.fixed_attitude",
    "MissionAnalysis.Models.Illumination": "mission_analysis.model.illumination",
    # function references recorded as provenance (arity dropped)
    "AuthorityContext.new!/1": "authority_context.new",
    "CadenceImport.from_campaign_artifact": "cadence_import.from_campaign_artifact",
    "CadenceImport.from_operator_review_package": "cadence_import.from_operator_review_package",
    "CadenceImport.from_proposed_contact": "cadence_import.from_proposed_contact",
    "CadenceImport.from_strategy_artifact": "cadence_import.from_strategy_artifact",
    "campaign_plan_with_local_search/2": "campaign_plan_with_local_search",
    "CampaignPlanner.request_validation_report/3": "campaign_planner.request_validation_report",
    "CandidateRefresh.run/2": "candidate_refresh.run",
    "certified_local_search/4": "certified_local_search",
    "Communications.DownlinkLinkBudget.build/2": "downlink_link_budget.build",
    "downlink_link_budget/2": "downlink_link_budget",
    "Environment.model_capabilities/0": "environment.model_capabilities",
    "Environment.provider_capabilities/0": "environment.provider_capabilities",
    "Environment.TabularEarthOrientationProvider.fetch_from_file/4": "tabular_earth_orientation_provider.fetch_from_file",
    "OrbitData.import_ccsds_oem": "orbit_data.import_ccsds_oem",
    "OrbitData.import_ccsds_oem/2": "orbit_data.import_ccsds_oem",
    "OrbitData.import_ccsds_opm": "orbit_data.import_ccsds_opm",
    "OrbitData.import_ccsds_opm/2": "orbit_data.import_ccsds_opm",
    "OrbitData.import_orbit_data_from_file/3": "orbit_data.import_orbit_data_from_file",
    "OrbitData.import_simple_json": "orbit_data.import_simple_json",
    "OrbitData.import_simple_json/2": "orbit_data.import_simple_json",
    "OrbitData.inspect_ccsds_omm/2": "orbit_data.inspect_ccsds_omm",
    "OrbitData.inspect_tle": "orbit_data.inspect_tle",
    "OrbitData.inspect_tle/2": "orbit_data.inspect_tle",
    "Policy.bundle!": "policy.bundle",
    "resource_state_trace/3": "resource_state_trace",
    "ResourceStateTrace.trace/3": "resource_state_trace.trace",
    "Schema.validate_artifact": "schema.validate_artifact",
    "Study.Manifest": "study_manifest",
    "Study.Manifest.from_map/1 + OrbitalDynamics.StudyRunner.validate_run_inputs/2":
        "study_manifest.from_map + study_runner.validate_run_inputs",
    "Timeline.transition_application_report/3": "timeline.transition_application_report",
    "Validation.ExternalTruth.OrekitJ2DragEnvelope": "external_truth.orekit_j2_drag_envelope",
    "Validation.ExternalTruth.OrekitLeoCase": "external_truth.orekit_leo_case",
}

# Strings that remain module-shaped by design (profiler frames in recorded observations, etc.)
EXCLUDE_PREFIXES = ("packages/orbital_core/docs/mission_planning/",)


def files():
    out = subprocess.run(["git", "ls-files", "packages", "apps"], capture_output=True, text=True, check=True).stdout.split("\n")
    for f in out:
        if not f or f.startswith(EXCLUDE_PREFIXES) or "/deps/" in f or "/_build/" in f or f.startswith("packages/orbital_planning/deps"):
            continue
        if f.endswith((".ex", ".exs", ".json", ".md", ".heex", ".js", ".ts", ".vue", ".txt", ".yaml", ".yml", ".csv")):
            yield f


def main():
    pairs = []
    for old, new in TABLE.items():
        pairs.append((f'"Elixir.{P}{old}"', f'"{new}"'))
        pairs.append((f'"{P}{old}"', f'"{new}"'))
    changed = 0
    for f in files():
        try:
            s = open(f, encoding="utf-8").read()
        except Exception:
            continue
        t = s
        for a, b in pairs:
            if a in t:
                t = t.replace(a, b)
        # JSON-escaped forms inside string-embedded JSON are not rewritten.
        if t != s:
            open(f, "w", encoding="utf-8").write(t)
            changed += 1
    print("files changed:", changed)


main()
