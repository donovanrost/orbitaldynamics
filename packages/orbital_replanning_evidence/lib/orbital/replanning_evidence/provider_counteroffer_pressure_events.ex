defmodule Orbital.ReplanningEvidence.ProviderCounterofferPressureEvents do
  @moduledoc false

  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.PressureEvent

  @fields ~w(provider_counteroffer_status provider_counteroffer_negotiation_state
             provider_counteroffer_reason_code provider_counteroffer_cost_delta
             provider_counteroffer_lock_deadline_s provider_counteroffer_lock_deadline_status
             provider_counteroffer_import_status import_readiness_status import_classification
             provider_counteroffer_starts_at_s provider_counteroffer_ends_at_s
             provider_counteroffer_start_delta_s provider_counteroffer_end_delta_s
             provider_counteroffer_duration_delta_s plan_impact_status
             affected_station_calendar_entry_ids affected_provider_entry_ids
             impact_counteroffer_ids ground_station_id starts_at_s ends_at_s
             station_calendar_entry_id station_calendar_provider_id
             station_calendar_provider_entry_id station_availability required_operator_action)

  @assumptions %{
    "provider_write" => "not_performed_by_strategy_branch",
    "schedule_mutation" => "not_performed_by_strategy_branch",
    "operator_authority" => "not_granted_by_strategy_branch"
  }

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  defp spec do
    %{
      type: "provider_counteroffer_pressure",
      scope: "provider_counteroffer",
      reason: &pressure_reasons/1,
      reviewable: &reviewable?/1,
      fields: @fields,
      extra: &extra/1,
      key: [&provider_counteroffer_id/1],
      identity: [
        &provider_counteroffer_id/1,
        "station_calendar_entry_id",
        "station_calendar_provider_entry_id",
        "id"
      ],
      prefixes:
        {"derived_provider_counteroffer_pressure_", "Derived provider-counteroffer review "}
    }
  end

  defp extra(row) do
    %{
      "provider_counteroffer_id" => provider_counteroffer_id(row),
      "source_provider_counteroffer" => Map.get(row, "source_provider_counteroffer", row),
      "assumptions" => @assumptions
    }
  end

  defp pressure_reasons(row) do
    [
      "provider_counteroffer_review",
      row["plan_impact_status"] && "provider_counteroffer_plan_impact",
      row["provider_counteroffer_import_status"] &&
        "provider_counteroffer_import_readiness",
      row["import_readiness_status"] && "provider_counteroffer_import_readiness",
      ScalarValues.numeric_or_nil(row["provider_counteroffer_cost_delta"]) &&
        "provider_counteroffer_cost_delta",
      timing_shift?(row) && "provider_counteroffer_timing_shift",
      ScalarValues.numeric_or_nil(row["provider_counteroffer_lock_deadline_s"]) &&
        "provider_counteroffer_lock_deadline"
    ]
    |> Enum.reject(&(&1 in [nil, false, ""]))
    |> Enum.uniq()
  end

  defp timing_shift?(row) do
    Enum.any?(
      [
        row["provider_counteroffer_start_delta_s"],
        row["provider_counteroffer_end_delta_s"],
        row["provider_counteroffer_duration_delta_s"]
      ],
      fn value ->
        case ScalarValues.numeric_or_nil(value) do
          nil -> false
          number -> number != 0
        end
      end
    )
  end

  defp reviewable?(row) do
    ScalarValues.stable_id_string?(provider_counteroffer_id(row)) and
      row["reviewable"] == true and
      row["required_operator_action"] == "review_provider_counteroffer"
  end

  defp provider_counteroffer_id(row) do
    row["provider_counteroffer_id"] ||
      get_in(row, ["source_provider_counteroffer", "provider_counteroffer_id"]) ||
      row["id"]
  end
end
