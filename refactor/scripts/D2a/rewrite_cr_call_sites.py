#!/usr/bin/env python3
"""Point the candidate refresh call sites of CandidateRefresh.SourceReports.<Family>.reports/2 at
Families.Collect.refresh_reports/2.

Rewrites `&Alias.fun/2` captures and `Collect.reports_fun(:family)` into one-argument captures of
the registry, drops the inherit-function argument of the `reports_fun.(refresh, inherit)` calls and
removes the aliases of the deleted modules. Run from the repository root with the files as args."""
import re, sys

TABLE = {
    ("ContactContentionResolutionSourceReports", "reports"): "contact_contention_resolution",
    ("ConstraintSourceReports", "reports"): "constraint",
    ("ObjectiveSourceReports", "objective_satisfaction_reports"): "objective_satisfaction",
    ("ObjectiveSourceReports", "objective_tradeoff_reports"): "objective_tradeoff",
    ("ResourceSourceReports", "resource_projection_reports"): "resource_projection",
    ("ResourceSourceReports", "resource_filter_reports"): "resource_filter",
    ("ScoreTermSourceReports", "reports"): "score_term",
    ("TimelineDiffSourceReports", "reports"): "timeline_diff",
    ("ContactFilterSourceReports", "reports"): "contact_filter",
    ("ContactIntentSourceReports", "reports"): "contact_intent",
    ("StationCalendarSourceReports", "reports"): "station_calendar",
    ("StationReservationSourceReports", "reports"): "station_reservation",
    ("CommandWindowSourceReports", "reports"): "command_window",
    ("ManeuverReviewSourceReports", "reports"): "maneuver_review",
    ("OperationalTimelineSourceReports", "reports"): "operational_timeline",
    ("TimelineDependencyImpactSourceReports", "reports"): "timeline_dependency_impact",
    ("TimelineLifecycleStateSourceReports", "reports"): "timeline_lifecycle_state",
    ("TimelinePublicationSourceReports", "reports"): "timeline_publication",
    ("TimelineTransitionApplicationSourceReports", "reports"): "timeline_transition_application",
    ("TimelineIntegritySourceReports", "reports"): "timeline_integrity",
    ("FreshnessBudgetSourceReports", "freshness_reports"): "freshness",
    ("FreshnessBudgetSourceReports", "refresh_budget_reports"): "refresh_budget",
    ("ModelValidationSourceReports", "model_acceptance_reports"): "model_acceptance",
    ("ModelValidationSourceReports", "validation_safety_case_summaries"): "validation_safety_case",
    ("ReadinessQualityGateSourceReports", "operational_readiness_reports"): "operational_readiness",
    ("ReadinessQualityGateSourceReports", "quality_gate_reports"): "quality_gate",
    ("SchemaValidationSourceReports", "reports"): "schema_validation",
    ("ContactContentionSourceReports", "reports"): "contact_contention",
    ("CandidateOutcomeSourceReports", "candidate_diff_reports"): "candidate_diff",
    ("CandidateOutcomeSourceReports", "candidate_rejection_reports"): "candidate_rejection",
    ("ProviderCounterofferSourceReports", "reports"): "provider_counteroffer",
}
ALIAS = re.compile(r"\n  alias OrbitalDynamics\.CandidateRefresh\.SourceReports\.\w+,\n    as: \w+\n")
COLLECT = "  alias OrbitalDynamics.CampaignEvidence.Families.Collect\n"

def snake(alias):
    return re.sub(r"(?<!^)(?=[A-Z])", "_", alias.removesuffix("SourceReports")).lower()


for path in sys.argv[1:]:
    s = open(path).read()
    orig = s

    def capture(m):
        family = TABLE.get((m.group(1), m.group(2))) or snake(m.group(1))
        return f"&Collect.refresh_reports(:{family}, &1)"

    s = re.sub(r"&(\w+SourceReports)\.(\w+)/2", capture, s)
    s = re.sub(r"Collect\.reports_fun\(:(\w+)\)", r"&Collect.refresh_reports(:\1, &1)", s)
    s = re.sub(r"(\w+SourceReports)\.reports\((\w+)\)", lambda m: f"Collect.refresh_reports(:{TABLE.get((m.group(1), 'reports')) or snake(m.group(1))}, {m.group(2)})", s)
    s = re.sub(r"reports_fun\.\(\s*(\w+),\s*&ResultArtifactTrustBoundary\.inherit(?:_quality_gate)?/2\s*\)", r"reports_fun.(\1)", s)
    s = re.sub(r"source_reports_fun\.\(\s*(\w+),\s*&ResultArtifactTrustBoundary\.inherit/2\s*\)", r"source_reports_fun.(\1)", s)
    s = ALIAS.sub("\n", s)
    if "Collect." in s and COLLECT not in s:
        s = re.sub(r"(defmodule [\w.]+ do\n  @moduledoc [^\n]*\n)", lambda m: m.group(1) + "\n" + COLLECT, s, count=1)
    if s != orig:
        open(path, "w").write(s)
        print("rewrote", path)
