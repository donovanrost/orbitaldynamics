"""D2d: generate campaign_planner/event_risk_indicator.ex (the event -> risk indicator table) from the
old event_risk_indicator/* clauses. Copied fields and constants come from the old source."""
import re, sys
sys.path.insert(0, "refactor/scripts/D2d")
from extract_events import analyse

OUT = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/event_risk_indicator.ex"
C = lambda f: '{:copy, "%s"}' % f
K = lambda s: '{:const, %s}' % s
FIRST = lambda *e: "{:first, [%s]}" % ", ".join(e)
STATION = '{:first, [{:fun, &BranchEventNormalizer.ground_station_id/1}, {:const, "default"}]}'
GS = "{:fun, &BranchEventNormalizer.ground_station_id/1}"
BLOCKED_KEYS = "readiness_level import_classification operational_readiness_status readiness_gate_status readiness_gate_classification quality_gate_status gate_status gate_classification required_operator_action".split()
HIGH_KEYS = "validation_status issue_severity model_acceptance_status model_status validation_safety_case_status evidence_status freshness_status state_quality_status refresh_budget_status candidate_limit_status required_operator_action".split()
sev = lambda keys, vals: '{:if_any_in, [%s], RiskSeverity.%s(), {:const, "high"}, {:const, "medium"}}' % (", ".join(C(k) for k in keys), vals)

def text(s):
    """Translate a reason literal with #{event[..] || ..} interpolations to a {:text, parts} expression."""
    s = s.strip()
    if not (s.startswith('"') and s.endswith('"')): return None
    body = s[1:-1]
    if "#{" not in body: return K(s)
    parts = []
    pos = 0
    for m in re.finditer(r'#\{(.*?)\}(?=[^"]|$)', body):
        pass
    i = 0
    out = []
    while i < len(body):
        j = body.find("#{", i)
        if j < 0:
            out.append(body[i:]); break
        if j > i: out.append(body[i:j])
        depth, k = 1, j + 2
        while depth:
            if body[k] == "{": depth += 1
            elif body[k] == "}": depth -= 1
            k += 1
        out.append(("expr", body[j + 2:k - 1])); i = k
    exprs = []
    for p in out:
        if isinstance(p, str): exprs.append('"%s"' % p.replace('"', '\\"'))
        else:
            terms = [t.strip() for t in p[1].split(" || ")]
            tr = []
            for t in terms:
                m = re.fullmatch(r'event\["(\w+)"\]', t)
                if m: tr.append(C(m.group(1)))
                elif re.fullmatch(r'[\d.]+', t): tr.append("{:const, %s}" % t)
                elif t == "station": tr.append("{:bound, :station}")
                else: return None
            exprs.append(tr[0] if len(tr) == 1 else FIRST(*tr))
    return "{:text, [%s]}" % ", ".join(exprs)

# event type -> overrides {fields: {...}, bind: "...", copy_extra: [...], drop: [...], take: "x"}
SPECIAL = {
  "operational_readiness_pressure": dict(fields={"severity": sev(BLOCKED_KEYS, "blocked"), "reason": FIRST(C("readiness_gate_reason"), K('"operational readiness pressure requires review before import"'))}),
  "quality_gate_pressure": dict(fields={"severity": sev(BLOCKED_KEYS, "blocked"), "reason": FIRST(C("gate_reason"), K('"quality gate pressure requires review before import"'))}),
  "provider_counteroffer_pressure": dict(fields={"severity": FIRST(C("severity"), K('"medium"')), "reason": FIRST(C("provider_counteroffer_reason"), C("reason"), K('"provider counteroffer requires operator review before schedule import"'))}),
  "approval_boundary_pressure": dict(fields={"severity": FIRST(C("severity"), K('"medium"')), "reason": FIRST(C("approval_boundary_reason"), C("reason"), K('"approval boundary pressure requires operator review before automation"'))}),
  "relay_data_path_pressure": dict(fields={"severity": "{:fun, &Hooks.relay_data_path_severity/1}", "reason": "{:fun, &Hooks.relay_data_path_reason/1}"}),
  "station_throughput_feedback": dict(bind="[station: %s]" % STATION, fields={"ground_station_id": GS, "starts_at_s": FIRST(C("starts_at_s"), C("source_starts_at_s")), "ends_at_s": FIRST(C("ends_at_s"), C("source_ends_at_s")), "value": C("station_throughput_factor")}),
  "contact_success_feedback": dict(bind="[station: %s]" % STATION, fields={"ground_station_id": GS, "starts_at_s": FIRST(C("starts_at_s"), C("source_starts_at_s")), "ends_at_s": FIRST(C("ends_at_s"), C("source_ends_at_s")), "value": C("contact_success_factor")}),
  "observation_success_feedback": dict(fields={"starts_at_s": FIRST(C("starts_at_s"), C("source_starts_at_s")), "ends_at_s": FIRST(C("ends_at_s"), C("source_ends_at_s"))}),
  "downlink_demand_feedback": dict(bind="[station: %s]" % STATION, fields={"ground_station_id": GS}),
  "maneuver_execution_uncertainty_feedback": dict(fields={
      "type": '{:cond, [{[{:member, "execution_uncertainty_status", "missing"}], {:const, "maneuver_execution_uncertainty_missing"}}], {:const, "maneuver_execution_uncertainty_high"}}',
      "reason": '{:cond, [{[{:member, "execution_uncertainty_status", "missing"}], {:text, ["maneuver ", %s, " is missing execution uncertainty for branch refresh"]}}], {:text, ["maneuver ", %s, " execution uncertainty exceeds branch feedback thresholds"]}}' % (C("activity_id"), C("activity_id"))}),
  "ground_station_outage": dict(fields={"ground_station_id": GS, "reason": '{:text, ["station ", %s, " unavailable during branch window"]}' % GS}),
  "ground_station_reserved": dict(fields={"ground_station_id": GS, "reason": '{:text, ["station ", %s, " reserved during branch window"]}' % GS,
      "station_reservation_id": FIRST(C("station_reservation_id"), C("reservation_id")), "station_reserved_by": FIRST(C("station_reserved_by"), C("reserved_by")),
      "station_reservation_status": FIRST(C("station_reservation_status"), C("reservation_status")), "station_reservation_match_status": FIRST(C("station_reservation_match_status"), C("reservation_match_status"))}),
  "reduced_downlink_capacity": dict(fields={"ground_station_id": GS, "reason": '{:text, ["downlink capacity reduced to ", %s]}' % FIRST(C("capacity_fraction"), "{:const, 1.0}")}),
  "downlink_completion_gap": dict(fields={"ground_station_id": GS, "reason": "{:fun, &Hooks.downlink_completion_gap_reason/1}"}),
  "resource_margin_pressure": dict(hook="resource_margin"),
  "resource_availability_constraint": dict(hook="resource_availability"),
  "degraded_spacecraft": dict(hook="degraded_spacecraft"),
}

def block_name(head, ty): return ty

def main():
    clauses = analyse()
    rows = []   # (event types, row source)
    seen = set()
    for r in clauses:
        if r.get("none") or "entries" not in r: continue
        h = r["head"]
        m = re.search(r'"type" => "(\w+)"', h)
        types = [m.group(1)] if m else None
        if h.startswith('%{"type" => type}'):
            types = ["schema_validation_pressure", "model_acceptance_pressure", "validation_safety_case_pressure", "refresh_budget_pressure", "refresh_freshness_pressure"] if r["file"] == "governance_pressure" else ["missed_maneuver", "delayed_maneuver"]
        if not types:
            continue
        if r["file"] == "review_pressure" and types == ["provider_counteroffer_pressure"]:
            continue  # shadowed by the governance clause (the first clause that yields rows wins)
        for t in types: seen.add(t)
        e = dict(r["entries"])
        sp = SPECIAL.get(types[0], {})
        if sp.get("hook"):
            rows.append((types, "{:fun, &Hooks.%s/1}" % sp["hook"])); continue
        fields, copies = {}, []
        for k, v in e.items():
            if v == f'event["{k}"]': copies.append(k)
            elif re.fullmatch(r'"[^"]*"', v) and k != "reason": fields[k] = K(v)
            elif k == "reason":
                t = text(v)
                if t: fields[k] = t
                else: fields[k] = "MANUAL(%s)" % v
            elif re.fullmatch(r'event\["(\w+)"\]', v): fields[k] = C(re.fullmatch(r'event\["(\w+)"\]', v).group(1))
            elif k == "type" and v == "type": fields[k] = C("type")
            else: fields[k] = "MANUAL(%s)" % v
        if r["take"]: copies_src = "PressureRiskFields.fields(:%s)" % r["take"]
        else: copies_src = None
        fields.update(sp.get("fields", {}))
        if types[0] in ("missed_maneuver", "delayed_maneuver"): fields["type"] = C("type")
        if len(types) == 5:
            fields["type"] = C("type")
            fields.pop("reason", None); fields["severity"] = sev(HIGH_KEYS, "validation_high")
        out = []
        if copies_src: out.append(f"          copy: {copies_src},")
        elif copies:
            words = sorted(copies); lines, cur = [], ""
            for w in words:
                if len(cur) + len(w) + 1 > 80 and cur: lines.append(cur); cur = w
                else: cur = (cur + " " + w).strip()
            lines.append(cur)
            out.append("          copy: ~w(\n            " + "\n            ".join(lines) + "\n          ),")
        if sp.get("bind"): out.append(f"          bind: {sp['bind']},")
        out.append("          fields: %{\n" + ",\n".join(f'            "{k}" => {v}' for k, v in sorted(fields.items())) + "\n          }")
        body = "%{\n" + "\n".join(out) + "\n        }"
        if len(types) == 5:
            validation_reasons = {
              "schema_validation_pressure": ('"schema validation "', FIRST(C("validated_contract"), C("validated_artifact_family"), K('"artifact"'))),
              "model_acceptance_pressure": ('"model acceptance "', FIRST(C("model_id"), C("report_id"), K('"report"'))),
              "validation_safety_case_pressure": ('"validation safety case "', FIRST(C("evidence_ref"), C("report_id"), K('"summary"'))),
              "refresh_budget_pressure": ('"refresh budget "', FIRST(C("feedback_key"), C("candidate_limit_status"), K('"report"'))),
              "refresh_freshness_pressure": ('"refresh freshness "', FIRST(C("freshness_status"), C("state_quality_status"), K('"report"'))),
            }
            for t in types:
                a, b = validation_reasons[t]
                rows.append(([t], body.replace('"severity" =>', '"reason" => {:text, [%s, %s, " requires review"]},\n            "severity" =>' % (a, b))))
        else:
            rows.append((types, body))
    # assemble
    lines = []
    for types, body in rows:
        for t in types:
            if body.startswith("{:fun"):
                lines.append(f'      "{t}" => {body}')
            else:
                lines.append(f'      "{t}" => [\n        {body}\n      ]')
    entries = ",\n".join(sorted(lines, key=lambda l: re.match(r'\s+"(\w+)"', l).group(1)))
    src = f'''defmodule OrbitalDynamics.CampaignPlanner.EventRiskIndicator do
  @moduledoc """
  The risk indicators a branch event yields.

  `declarations/0` maps an event `"type"` to its indicator rows: a list of `Orbital.Lineage.Risk` row
  declarations over the event, or `{{:fun, fun}}` (`fun.(event)` returns the indicators) for the few events that
  need code (`EventRiskIndicator.Hooks`). Event types the table does not name yield no indicators.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity
  alias OrbitalDynamics.CampaignPlanner.BranchEventNormalizer
  alias OrbitalDynamics.CampaignPlanner.EventRiskIndicator.Hooks
  alias OrbitalDynamics.CampaignPlanner.PressureRiskFields
  alias Orbital.Lineage.Risk

  @doc "The indicators of `event` (`[]` for an event type without a declaration)."
  @spec indicators(map()) :: [map()]
  def indicators(%{{"type" => type}} = event) do
    case Map.get(declarations(), type) do
      nil -> []
      {{:fun, hook}} -> hook.(event)
      rows -> Risk.rows(%{{gate: [], rows: rows}}, event)
    end
  end

  def indicators(_event), do: []

  @doc "Event type => rows (or hook)."
  def declarations do
    %{{
{entries}
    }}
  end
end
'''
    open(OUT, "w").write(src)
    print("types:", len(seen))
    print("MANUAL:", src.count("MANUAL("))

main()
