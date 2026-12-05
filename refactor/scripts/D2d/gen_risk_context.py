"""D2d: generate families/<family>/risk_context.ex from the old RecommendationRiskContext
modules. Run from the repo root before the old modules are deleted (kept for replay)."""
import re, os, sys

OLD = "packages/orbital_dynamics/lib/orbital_dynamics/recommendation_risk_context"
NEW = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families"
NS = "OrbitalDynamics.CampaignEvidence.Families"

TYPE_RISK = '["type", "risk_type"]'

# file -> [(family, match spec source, field-pair source (None = whole file), scope for groups)]
SPECS = {
    "approval_boundary": [("approval_boundary", '[%{"feedback_scope" => "approval_boundary"}, %{"type" => "approval_boundary_pressure"}]')],
    "capacity_pack": [("capacity_pack", '[%{"feedback_scope" => "contact_contention_resolution"}, %{"capacity_pack_group_id" => :present}]')],
    "contact_contention": [("contact_contention", '%{"feedback_scope" => "contact_contention"}')],
    "contact_contention_resolution": [("contact_contention_resolution", '%{"feedback_scope" => "contact_contention_resolution"}')],
    "contact_filter": [("contact_filter", '%{"feedback_scope" => "contact_filter"}')],
    "contact_intent": [("contact_intent", '%{' + TYPE_RISK + ' => "downlink_completion_gap", "feedback_scope" => "contact_intent"}')],
    "execution_success_feedback": [("execution_success_feedback", '%{' + TYPE_RISK + ' => {:in, ["command_success_rate_low", "maneuver_success_rate_low"]}}')],
    "maneuver_execution_uncertainty": [("maneuver_execution_uncertainty", '[%{' + TYPE_RISK + ' => {:in, ["maneuver_execution_uncertainty_high", "maneuver_execution_uncertainty_missing"]}}, %{"feedback_scope" => "maneuver_execution_uncertainty"}]')],
    "objective_satisfaction": [("objective_satisfaction", '%{"feedback_scope" => "objective_satisfaction"}')],
    "objective_tradeoff": [("objective_tradeoff", '%{"feedback_scope" => "objective_tradeoff"}')],
    "operational_feedback": [("operational_feedback", '%{' + TYPE_RISK + ' => {:in, ["contact_success_rate_low", "observation_success_rate_low", "station_throughput_factor_low"]}}')],
    "provider_reservation_request": [("provider_reservation_request", '[%{"feedback_scope" => "contact_allocation_provider_reservation_request"}, %{"type" => "provider_reservation_request_review"}]')],
    "relay_data_path": [("relay_data_path", '%{' + TYPE_RISK + ' => "relay_data_path_pressure"}')],
    "resource_filter": [("resource_filter", '%{"feedback_scope" => "resource_filter"}')],
    "resource_margin": [("resource_margin", '[%{"resource_field" => {:in, ["fuel_margin", "power_margin", "storage_margin", "downlink_margin", "thermal_margin_c"]}}, %{"type" => {:in, ["fuel_margin_low", "power_margin_low", "storage_margin_low", "downlink_margin_low", "thermal_margin_c_low"]}}]')],
    "resource_projection": [("resource_projection", '%{"feedback_scope" => "resource_projection"}')],
    "score_term": [("score_term", '%{"feedback_scope" => "score_term"}')],
    "station_calendar": [("station_calendar", '[%{"feedback_scope" => "station_calendar"}, %{' + TYPE_RISK + ' => {:in, ["ground_station_reserved", "ground_station_outage", "reduced_downlink_capacity"]}}]')],
    "station_reservation_conflict": [("station_reservation_conflict", '%{"feedback_scope" => "contact_allocation", "station_reservation_match_status" => :present}')],
    "station_reservation_hold_import_readiness": [("station_reservation_hold_import_readiness", '[%{"station_reservation_hold_import_status" => :present}, %{"station_reservation_hold_import_readiness_status" => :present}, %{"source_station_reservation_hold_import_readiness_summary" => :present}]')],
    "timeline_activity_lifecycle_state": [("timeline_activity_lifecycle_state", '[%{"type" => "timeline_activity_lifecycle_state_review"}, %{"feedback_scope" => "timeline_activity_lifecycle_state"}]')],
    "timeline_activity_precondition": [("timeline_activity_precondition", '[%{"type" => "timeline_activity_precondition_review"}, %{"feedback_scope" => "timeline_activity_precondition"}]')],
    "timeline_dependency_impact": [("timeline_dependency_impact", '[%{"type" => "timeline_dependency_impact"}, %{"feedback_scope" => "timeline_dependency_impact"}]')],
    "timeline_integrity": [("timeline_integrity", '[%{' + TYPE_RISK + ' => "timeline_integrity_issue"}, %{"feedback_scope" => "timeline_integrity"}]')],
    "timeline_lifecycle_state": [("timeline_lifecycle_state", '[%{"type" => "timeline_lifecycle_state_review"}, %{"feedback_scope" => "timeline_lifecycle_state"}]')],
    "timeline_preservation": [("timeline_preservation", '[%{"type" => "timeline_preservation_review"}, %{"feedback_scope" => "timeline_preservation"}]')],
    "timeline_publication": [("timeline_publication", '[%{"type" => "timeline_publication_pressure"}, %{"feedback_scope" => "timeline_publication"}]')],
}
VALIDATION = {  # attribute -> (family, scope, type)
    "model_acceptance_fields": ("model_acceptance", "model_acceptance", "model_acceptance_pressure"),
    "schema_validation_fields": ("schema_validation", "schema_validation", "schema_validation_pressure"),
    "validation_safety_case_fields": ("validation_safety_case", "validation_safety_case", "validation_safety_case_pressure"),
    "refresh_budget_fields": ("refresh_budget", "refresh_budget", "refresh_budget_pressure"),
    "refresh_freshness_fields": ("freshness", "refresh_freshness", "refresh_freshness_pressure"),
}

KEYS = r'(\[[^\]]*\]|"[^"]*")'

def norm(keys):
    keys = re.sub(r"\s+", " ", keys.strip())
    keys = re.sub(r"\[ ", "[", keys)
    keys = re.sub(r" \]", "]", keys)
    keys = re.sub(r",\s*\]", "]", keys)
    return keys

def pairs_from_context(src):
    out = []
    body = src[src.index("def context(risks) when is_list(risks)"):]
    body = body[:body.index("def context(_risks)")]
    for m in re.finditer(r'"([a-z_0-9]+)"\s*=>\s*(risk_context_values|margin_context_values)\(\s*\w+,\s*(.*?)\)\s*(?=,\s*"[a-z_0-9]+"\s*=>|\s*\}\s*\|>)', body, re.S):
        out_key, fn, args = m.groups()
        if fn == "risk_context_values":
            out.append((out_key, norm(args)))
        else:
            fm = re.match(r'"([a-z_0-9]+)",\s*:(value|threshold)', args.strip())
            f, kind = fm.groups()
            keys = (f, "resource_margin_value") if kind == "value" else (f + "_threshold", "resource_margin_threshold")
            out.append((out_key, ("first", f, keys)))
    return out

def pairs_from_attr(src, attr):
    m = re.search(r"@%s \[(.*?)\n  \]" % attr, src, re.S)
    return [(a, norm(b)) for a, b in re.findall(r'\{\s*"([a-z_0-9]+)",\s*' + KEYS + r"\s*\}", m.group(1))]

def render_source(source):
    if isinstance(source, tuple):
        _, f, keys = source
        ks = ", ".join('"%s"' % k for k in keys)
        return '{:first, %%{"resource_field" => "%s"}, [%s]}' % (f, ks)
    return source

def common_prefix(keys):
    best = ""
    cands = {}
    for k in keys:
        parts = k.split("_")
        for i in range(1, len(parts)):
            p = "_".join(parts[:i]) + "_"
            cands[p] = cands.get(p, 0) + 1
    ok = [p for p, c in cands.items() if c == len(keys)]
    return max(ok, key=len) if ok else ""

def write(family, match, pairs, doc):
    keys = [k for k, _ in pairs]
    prefix = common_prefix(keys)
    fields = []
    for k, src in pairs:
        fields.append('        {"%s", %s}' % (k[len(prefix):], render_source(src)))
    camel = "".join(w.capitalize() for w in family.split("_"))
    d = f"{NEW}/{family}"
    os.makedirs(d, exist_ok=True)
    text = f'''defmodule {NS}.{camel}.RiskContext do
  @moduledoc """
  The risk-context declaration of the {family} family: {doc} (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{{
      prefix: "{prefix}",
      match: {match},
      fields: [
{(","+chr(10)).join(fields)}
      ]
    }}
  end
end
'''
    open(f"{d}/risk_context.ex", "w").write(text)

if __name__ == "__main__":
    for fname, specs in SPECS.items():
        src = open(f"{OLD}/{fname}.ex").read()
        if "@fields [" in src:
            pairs = pairs_from_attr(src, "fields")
        else:
            pairs = pairs_from_context(src)
        n_ctx = len(re.findall(r"risk_context_values|margin_context_values", src.split("def context(risks)")[-1])) if "@fields [" not in src else None
        family, match = specs[0]
        print(fname, len(pairs), n_ctx)
        write(family, match, pairs, "which risk rows belong to it and which of their values a recommendation collects")
    src = open(f"{OLD}/validation_refresh.ex").read()
    for attr, (family, scope, typ) in VALIDATION.items():
        pairs = pairs_from_attr(src, attr)
        match = '[%%{"feedback_scope" => "%s"}, %%{"type" => "%s"}]' % (scope, typ)
        print(family, len(pairs))
        write(family, match, pairs, "which risk rows belong to it and which of their values a recommendation collects")
