"""D2d: generate campaign_planner/event_risk_indicator/hooks.ex (the events that need code)."""
import sys, re
sys.path.insert(0, "refactor/scripts/D2d")
from extract_events import analyse

def words(ws, indent):
    lines, cur = [], ""
    for w in sorted(ws):
        if len(cur) + len(w) + 1 > 78 and cur: lines.append(cur); cur = w
        else: cur = (cur + " " + w).strip()
    lines.append(cur)
    return ("\n" + " " * indent).join(lines)

def copies(head_frag):
    for r in analyse():
        if not r.get("none") and head_frag in r["head"]:
            return [k for k, v in r["entries"].items() if v == f'event["{k}"]']
    raise KeyError(head_frag)

margin = copies("resource_margin_pressure")
avail = copies("resource_availability_constraint")
degraded = copies("degraded_spacecraft") if False else None
# the activity-type rows of a degraded spacecraft
branch = [r for r in analyse() if r["file"] == "branch_signal" and r["entries"] and "spacecraft_id" in r["entries"] and "derivation_reasons" in r["entries"]][0]
dcopies = [k for k, v in branch["entries"].items() if v == f'event["{k}"]']

src = f'''defmodule OrbitalDynamics.CampaignPlanner.EventRiskIndicator.Hooks do
  @moduledoc """
  The events whose indicators need code: the dynamic resource field names, the activity-type rows a
  degraded spacecraft adds, the relay data path severity and reason, and the downlink gap reason.
  Everything they copy or build with constants is declared as `Orbital.Lineage.Risk` rows.
  """

  alias OrbitalDynamics.CampaignPlanner.ValueEncoding
  alias Orbital.Lineage.Risk

  @margin_copied ~w(
    {words(margin if False else [k for k in margin if k not in ("spacecraft_id",)], 4)}
  )

  @availability_copied ~w(
    {words([k for k in avail if k not in ("spacecraft_id",)], 4)}
  )

  @activity_type_copied ~w(
    {words([k for k in dcopies if k != "spacecraft_id"], 4)}
  )

  @constraint_reasons ~w(
    projected_activity_type_suppressed_by_resource_summary
    projected_activity_type_incompatible_with_resource_summary
  )

  @doc "A resource margin below its threshold; the margin field names the keys."
  def resource_margin(event) do
    field = event["resource_field"] || "resource_margin"
    value = Map.get(event, field)
    threshold = Map.get(event, field <> "_threshold")
    spacecraft_id = spacecraft_id(event)

    row(event, @margin_copied, %{{
      "type" => field <> "_low",
      "severity" => "medium",
      "reason" => "spacecraft #{{spacecraft_id}} #{{field}} #{{value}} below threshold #{{threshold}}",
      "value" => value,
      "spacecraft_id" => spacecraft_id,
      "resource_margin_risk_type" => field <> "_low",
      "resource_field" => field,
      "resource_margin_value" => value,
      "resource_margin_threshold" => threshold,
      "resource_margin_field_value" => margin_context(field, value, threshold)
    }})
  end

  @doc "A resource that is not available; the resource field names the keys."
  def resource_availability(event) do
    field = event["resource_field"] || "resource_available"
    risk_type = availability_risk_type(event, field)
    spacecraft_id = spacecraft_id(event)
    value = Map.get(event, field, Map.get(event, "available", false))

    row(event, @availability_copied, %{{
      "type" => risk_type,
      "severity" => "medium",
      "reason" => "spacecraft #{{spacecraft_id}} #{{field}} false constrains generated candidates",
      "value" => value,
      "spacecraft_id" => spacecraft_id,
      "resource_availability_risk_type" => risk_type,
      "resource_field" => field,
      "resource_availability_value" => value,
      field => value
    }})
  end

  @doc "A degraded spacecraft, plus one row per activity-type constraint its derivation reasons carry."
  def degraded_spacecraft(event) do
    spacecraft_id = spacecraft_id(event)

    reasons =
      event
      |> Map.get("derivation_reasons", [])
      |> List.wrap()
      |> Enum.filter(&(&1 in @constraint_reasons))

    row(event, [], %{{
      "type" => "spacecraft_degraded",
      "severity" => "high",
      "reason" => "spacecraft #{{spacecraft_id}} degraded",
      "spacecraft_id" => spacecraft_id
    }}) ++
      Enum.flat_map(reasons, fn reason ->
        types = event |> Map.get("incompatible_activity_types", []) |> Enum.join(", ")

        row(event, @activity_type_copied, %{{
          "type" => String.replace_prefix(reason, "projected_", ""),
          "severity" => "high",
          "reason" => "resource projection for #{{spacecraft_id}} constrains activity types #{{types}}",
          "spacecraft_id" => spacecraft_id,
          "derivation_reasons" => [reason]
        }})
      end)
  end

  @doc "A relay data path is high severity when its risk, custody or latency is bad."
  def relay_data_path_severity(event) do
    if event["risk_status"] in ["high", "critical"] or
         event["custody_status"] in ["missing_ack", "missing", "failed"] or
         event["latency_status"] in ["exceeds_limit", "late"],
       do: "high",
       else: "medium"
  end

  @doc "The relay route, ground station and statuses a relay data path indicator is about."
  def relay_data_path_reason(event) do
    [
      {{"relay route", "route_id"}},
      {{"ground station", "ground_station_id"}},
      {{"custody", "custody_status"}},
      {{"latency", "latency_status"}},
      {{"risk", "risk_status"}}
    ]
    |> Enum.flat_map(fn {{label, key}} ->
      if event[key] in [nil, ""], do: [], else: ["#{{label}} #{{event[key]}}"]
    end)
    |> case do
      [] -> "relay data path pressure"
      parts -> Enum.join(parts, "; ")
    end
  end

  @doc "Why a downlink completion gap indicator exists: the missed contacts and volume."
  def downlink_completion_gap_reason(event) do
    reason =
      [
        if(contact_gap?(event), do: contact_gap_reason(event)),
        if(volume_gap?(event), do: volume_gap_reason(event))
      ]
      |> Enum.reject(&is_nil/1)
      |> case do
        [] -> [contact_gap_reason(event)]
        reasons -> reasons
      end
      |> Enum.join("; ")

    if "storage_margin_low" in Map.get(event, "derivation_reasons", []) do
      "storage margin #{{event["storage_margin"]}} below threshold #{{event["storage_margin_threshold"]}}; " <>
        reason
    else
      reason
    end
  end

  defp contact_gap?(event) do
    is_number(event["required_contacts"]) and is_number(event["planned_contacts"]) and
      event["planned_contacts"] < event["required_contacts"]
  end

  defp volume_gap?(event) do
    is_number(event["required_downlink_mb"]) and is_number(event["planned_downlink_mb"]) and
      event["planned_downlink_mb"] < event["required_downlink_mb"]
  end

  defp volume_gap_reason(event),
    do:
      "planned downlink volume #{{event["planned_downlink_mb"]}} MB below required #{{event["required_downlink_mb"]}} MB"

  defp contact_gap_reason(event),
    do:
      "planned downlinks #{{event["planned_contacts"] || 0}} below required #{{event["required_contacts"] || 0}}"

  defp row(event, copy, computed),
    do: Risk.rows(%{{gate: [], rows: [%{{copy: copy, merge: fn _event -> computed end, fields: %{{}}}}]}}, event)

  defp availability_risk_type(event, "payload_available") do
    if "projected_spacecraft_degraded_payload_unavailable" in List.wrap(event["derivation_reasons"]),
      do: "spacecraft_degraded_payload_unavailable",
      else: "payload_unavailable"
  end

  defp availability_risk_type(_event, field), do: String.replace(field, "_available", "_unavailable")

  defp margin_context(field, value, threshold) when is_binary(field) and is_number(value),
    do: ValueEncoding.compact_map(%{{"field" => field, "value" => value, "threshold" => threshold}})

  defp margin_context(_field, _value, _threshold), do: nil

  # The spacecraft (or scenario) the event is about, as an encoded, non-blank id.
  defp spacecraft_id(event) do
    case ValueEncoding.encode_value(Map.get(event, "spacecraft_id") || Map.get(event, "scenario_id")) do{" "}
      value when value in [nil, ""] -> nil
      value -> value
    end
  end
end
'''
open("packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/event_risk_indicator/hooks.ex", "w").write(src)
