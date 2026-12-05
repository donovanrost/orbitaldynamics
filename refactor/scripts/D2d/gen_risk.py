"""D2d: generate families/<family>/risk.ex from the old *_replay_risk modules (before they are
deleted). Copied fields, constants and `keys` come from the old source; gates, bindings and the
computed fields are declared below. Hooks that need code are added by hand afterwards."""
import re, sys, os, textwrap
sys.path.insert(0, "refactor/scripts/D2d")
from extract_replay_risk import analyse
from oldsrc import read

OLD = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner"
NEW = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families"
NS = "OrbitalDynamics.CampaignEvidence.Families"
T = lambda f: '{true, "%s"}' % f
P = lambda f: '{:positive, "%s"}' % f

# family -> (file, index of the row map in the file, gate source, suppressed_by source, description)
CONFIG = {
  "candidate_diff": ("candidate_source_diff_replay_risk.ex", 0, [[T("branch_local_diff_pressure")]], "{:ref, :candidate_diff_event}", "candidate-diff pressure"),
  "timeline_diff": ("candidate_source_diff_replay_risk.ex", 1, [[T("branch_local_timeline_diff_pressure")]], "{:ref, :timeline_diff_event}", "timeline-diff pressure"),
  "candidate_rejection": ("candidate_source_rejection_filter_replay_risk.ex", 0, [[T("branch_local_rejection_pressure")], [T("branch_local_review_pressure"), T("branch_local_invalid_input_pressure"), P("rejected_count")]], "{:ref, :candidate_rejection}", "rejected, reviewable or invalid candidates"),
  "contact_filter": ("candidate_source_rejection_filter_replay_risk.ex", 1, [[T("branch_local_contact_filter_pressure")], [T("branch_local_candidate_suppression_pressure"), T("branch_local_invalid_contact_input_pressure"), T("branch_local_station_suppression_pressure")]], "{:ref, :contact_filter}", "suppressed candidates, invalid contact inputs or station suppression"),
  "command_window": ("candidate_source_report_replay_risk.ex", 0, [[T("branch_local_command_window_pressure")]], '%{"feedback_scope" => "command_window"}', "command-window pressure"),
  "objective_gap": ("candidate_source_report_replay_risk.ex", 1, [[T("branch_local_objective_gap_pressure")]], "{:ref, :objective_gap_event}", "objective-gap pressure"),
  "timeline_feedback": ("candidate_source_report_replay_risk.ex", 2, [[T("branch_local_timeline_feedback_pressure")]], "{:ref, :timeline_feedback_event}", "timeline-feedback pressure"),
  "operational_timeline": ("candidate_source_report_replay_risk.ex", 3, [[T("branch_local_operational_timeline_pressure")]], "{:ref, :operational_timeline_event}", "operational-timeline pressure"),
  "maneuver_review": ("candidate_source_report_replay_risk.ex", 4, [[T("branch_local_maneuver_review_pressure")]], '%{"feedback_scope" => "maneuver_review"}', "maneuver-review pressure"),
  "station_calendar": ("candidate_source_station_calendar_replay_risk.ex", 0, [[T("branch_local_station_calendar_pressure")], [T("branch_local_affected_contact_pressure"), T("branch_local_provider_contention_pressure"), T("branch_local_station_availability_pressure")]], "{:ref, :station_calendar}", "affected-contact, provider-contention or station-availability pressure"),
  "operational_readiness": ("candidate_source_operational_readiness_replay_risk.ex", 0, [[T("branch_local_review_pressure"), T("branch_local_import_pressure"), T("branch_local_execution_boundary_pressure"), P("review_gate_count"), P("blocked_gate_count"), P("non_passed_gate_count")]], "{:ref, :operational_readiness_event}", "review, blocked, analysis-only or import-boundary pressure"),
  "provider_counteroffer": ("candidate_source_provider_counteroffer_replay_risk.ex", 0, [[T("branch_local_counteroffer_pressure")], [T("branch_local_counteroffer_review_pressure"), T("branch_local_counteroffer_cost_pressure"), T("branch_local_counteroffer_timing_pressure"), T("branch_local_counteroffer_lock_pressure"), T("branch_local_counteroffer_import_readiness_pressure"), T("branch_local_plan_impact_pressure")]], "{:ref, :provider_counteroffer}", "provider counteroffer pressure"),
  "timeline_lifecycle_state": ("candidate_source_timeline_replay_risk.ex", 0, [[T("branch_local_lifecycle_review_pressure")]], "{:ref, :timeline_lifecycle_state_review}", "timeline lifecycle review pressure"),
  "timeline_dependency_impact": ("candidate_source_timeline_replay_risk.ex", 1, [[T("branch_local_timeline_dependency_impact_pressure")]], "{:ref, :timeline_dependency_impact}", "timeline dependency-impact pressure"),
  "timeline_integrity": ("candidate_source_timeline_replay_risk.ex", 2, [[T("branch_local_timeline_integrity_pressure")]], "{:ref, :timeline_integrity}", "timeline integrity pressure"),
  "timeline_activity_precondition": ("candidate_source_timeline_replay_risk.ex", 3, [[T("branch_local_timeline_activity_precondition_pressure")]], "{:ref, :timeline_precondition}", "timeline activity-precondition pressure"),
  "timeline_publication": ("candidate_source_timeline_replay_risk.ex", 4, [[T("branch_local_timeline_publication_pressure")]], "{:ref, :timeline_publication}", "timeline publication pressure"),
  "timeline_transition_application": ("candidate_source_timeline_replay_risk.ex", 5, [[T("branch_local_timeline_transition_application_pressure")]], "{:ref, :timeline_transition_application}", "timeline transition-application pressure"),
  "timeline_activity_state": ("candidate_source_timeline_replay_risk.ex", 6, [[T("branch_local_activity_state_review_pressure"), T("branch_local_activity_state_action_pressure"), '{:nonempty_map, "transition_decision_counts"}', '{:nonempty_map, "required_operator_action_counts"}', '{:nonempty_map, "import_action_counts"}']], "{:ref, :timeline_activity_lifecycle_state_review}", "timeline activity-state review pressure"),
  "quality_gate": ("candidate_source_validation_replay_risk.ex", 0, [[T("branch_local_review_pressure"), T("branch_local_import_pressure"), P("review_gate_count"), P("blocked_gate_count"), P("non_passed_gate_count")]], "{:ref, :quality_gate_event}", "review or import pressure"),
}
for fam, f, flags, sup, desc in [
  ("schema_validation", "schema_validation.ex", ["branch_local_validation_pressure", "branch_local_schema_error_pressure", "branch_local_schema_warning_pressure", "branch_local_remediation_pressure"], "{:ref, :schema_validation}", "failing, warning or remediation pressure"),
  ("freshness", "freshness.ex", ["branch_local_freshness_pressure", "branch_local_stale_pressure", "branch_local_unknown_pressure"], "{:ref, :refresh_freshness}", "stale or unknown state-quality pressure"),
  ("refresh_budget", "refresh_budget.ex", ["branch_local_budget_pressure", "branch_local_dropped_candidate_pressure", "branch_local_invalid_limit_pressure", "branch_local_candidate_limit_applied"], "{:ref, :refresh_budget}", "dropped-candidate, invalid-limit or candidate-limit pressure"),
  ("validation_safety_case", "validation_safety_case.ex", ["branch_local_review_pressure", "branch_local_blocking_pressure", "branch_local_schema_pressure", "branch_local_fixture_pressure"], "{:ref, :validation_safety_case}", "review, blocking, schema, model, readiness or quality-gate pressure"),
  ("model_acceptance", "model_acceptance.ex", ["branch_local_review_pressure", "branch_local_blocking_pressure", "branch_local_unknown_model_pressure"], "{:ref, :model_acceptance}", "review, blocking or unknown-model pressure"),
]:
    extra = {"schema_validation": ["error_count", "warning_count", "remediation_count"], "freshness": ["stale_reason_count", "unknown_reason_count"], "refresh_budget": ["dropped_candidate_count", "invalid_candidate_limit_policy_count"], "validation_safety_case": ["review_required_evidence_count", "blocked_evidence_count", "schema_error_count", "schema_warning_count", "model_blocked_count", "quality_gate_review_count", "quality_gate_blocked_count"], "model_acceptance": ["review_required_count", "blocked_count", "unknown_model_count"]}[fam]
    CONFIG[fam] = ("candidate_source_validation_replay_risk/" + f, 0, [[T(x) for x in flags] + [P(x) for x in extra]], sup, desc)

from risk_overrides import OVERRIDES

KEYS_PIPE = re.compile(r'replay_summary\s*\|>\s*Map\.get\("(\w+)",\s*%\{\}\)\s*\|>\s*map_keys\(\)')

def body_vars(src):
    return {m.group(1): m.group(2) for m in re.finditer(r'\n\s+(\w+) =\s*replay_summary\s*\|>\s*Map\.get\("(\w+)",\s*%\{\}\)\s*\|>\s*map_keys\(\)(?!\s*\|>)', src)}

def classify(out, v, vars_):
    v = re.sub(r"\s+", " ", v)
    m = re.fullmatch(r'Map\.get\( ?replay_summary, "(\w+)" ?\)', v)
    if m: return ("copy", m.group(1)) if m.group(1) == out else ("fields", '{:copy, "%s"}' % m.group(1))
    if re.fullmatch(r"\w+", v) and v in vars_: return ("keys", vars_[v])
    m = KEYS_PIPE.fullmatch(v)
    if m: return ("keys", m.group(1))
    return ("manual", v)

def wrap_words(words, indent):
    lines, cur = [], ""
    for w in words:
        if len(cur) + len(w) + 1 > 84 and cur:
            lines.append(cur); cur = w
        else:
            cur = (cur + " " + w).strip()
    lines.append(cur)
    return ("\n" + " " * indent).join(lines)

def gen(fam):
    file, idx, gate, sup, desc = CONFIG[fam]
    src = read(f"{OLD}/{file}")
    row = analyse(f"{OLD}/{file}")[idx]
    pos = [m.start() for m in re.finditer(r'%\{\n\s*"type" =>', src)][idx]
    starts = [m.start() for m in re.finditer(r"\n  defp? ", src)]
    lo = max(x for x in starts if x < pos)
    hi = min([x for x in starts if x > pos] + [len(src)])
    chunk = src[lo:hi]
    # the replay-risk function may delegate to a defp that builds the row: include the whole file's
    # previous defp when the chunk is the row builder (vars are assigned inside the same function)
    vars_ = body_vars(chunk)
    ov = OVERRIDES.get(fam, {})
    copy = list(row["copy"]); keys = dict(ov.get("keys_extra", {})); fields = {}; manual = {}
    for k, v in row["const"].items():
        fields[k] = '{:const, %s}' % v
    for k, v in row["other"].items():
        kind, val = classify(k, v, vars_)
        if kind == "copy": copy.append(val)
        elif kind == "keys": keys[k] = val
        elif kind == "fields": fields[k] = val
        else: manual[k] = val
    fields.update(ov.get("fields", {}))
    for k in ov.get("fields", {}):
        manual.pop(k, None); keys.pop(k, None)
    for k in list(manual):
        if k in keys: manual.pop(k)
    camel = "".join(w.capitalize() for w in fam.split("_"))
    gate_src = "[" + ", ".join("[" + ", ".join(g) + "]" for g in gate) + "]"
    out = [f'defmodule {NS}.{camel}.Risk do', '  @moduledoc """', f'  The risk of a {fam} provenance summary: {desc}.', '  """', '']
    uses = ov.get("bind", "") + "".join(fields.values())
    if "RiskSeverity" in uses: out.insert(4, f"  alias {NS}.RiskSeverity")
    if ov.get("hooks") and ("Risk." in ov["hooks"] or "Flags." in ov["hooks"]): out.insert(4, "  alias Orbital.Lineage.{Flags, Risk}")
    if len(out) > 5: out.insert(4, "")
    out.append('  @copied ~w(\n    ' + wrap_words(sorted(copy), 4) + '\n  )\n')
    out += ['  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."', '  def declaration do', '    %{', f'      gate: {gate_src},', f'      suppressed_by: {sup},', '      rows: [', '        %{', f'          name: :{fam},', '          copy: @copied,']
    if keys:
        out.append('          keys: %{')
        out.append(",\n".join(f'            "{k}" => "{v}"' for k, v in sorted(keys.items())))
        out.append('          },')
    if ov.get("bind"): out.append('          bind: ' + ov["bind"] + ',')
    out.append('          fields: %{')
    for k, v in sorted(fields.items()):
        out.append(f'            "{k}" => {v},')
    for k, v in sorted(manual.items()):
        out.append(f'            "{k}" => MANUAL({v}),')
    out[-1] = out[-1].rstrip(",")
    out += ['          }', '        }', '      ]', '    }', '  end']
    if ov.get("hooks"): out.append(ov["hooks"].rstrip("\n"))
    out += ['end', '']
    d = f"{NEW}/{fam}"; os.makedirs(d, exist_ok=True)
    open(f"{d}/risk.ex", "w").write("\n".join(out))
    return manual

if __name__ == "__main__":
    for fam in CONFIG:
        m = gen(fam)
        print(fam, "MANUAL:", list(m) if m else "-")
