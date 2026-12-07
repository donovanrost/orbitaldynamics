defmodule Orbital.ReplanningEvidence.ContactIntentRows.PressureBranches do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    CampaignEvidence.ActivityTiming,
    CampaignEvidence.DownlinkActivityNormalization,
    CampaignEvidence.RealizedFeedbackContext,
    ReplanningEvidence.ContactIntentRows.ReviewRowSources,
    CampaignEvidence.ScalarValues
  }

  def from_rows_with_source(rows_with_source) do
    Enum.flat_map(rows_with_source, fn {source_path, row} ->
      row
      |> normalize_pressure_row()
      |> build(source_path)
    end)
  end

  def identity_set(rows_with_source) do
    rows_with_source
    |> Enum.map(fn {_source_path, row} ->
      row
      |> normalize_pressure_row()
      |> identity()
    end)
    |> Enum.reject(&is_nil/1)
    |> MapSet.new()
  end

  def pressure_statuses_by_contact_id(rows_with_source) do
    rows_with_source
    |> identity_set()
    |> Enum.group_by(&elem(&1, 1), &elem(&1, 0))
    |> Map.new(fn {contact_id, statuses} ->
      {contact_id, statuses |> Enum.uniq() |> Enum.sort()}
    end)
  end

  def summaries_from_sources(
        summaries_with_source,
        excluded_identities
      ) do
    summaries_with_source
    |> Enum.reduce({excluded_identities, []}, fn summary_with_source, {seen, branches} ->
      {seen, summary_branches} =
        summary_with_source
        |> summary_pressure_rows()
        |> Enum.reduce({seen, []}, fn {source_path, row}, {seen, kept} ->
          row_identity = identity(row)

          cond do
            is_nil(row_identity) ->
              {seen, kept}

            MapSet.member?(seen, row_identity) ->
              {seen, kept}

            true ->
              {MapSet.put(seen, row_identity), kept ++ build(row, source_path)}
          end
        end)

      {seen, branches ++ summary_branches}
    end)
    |> elem(1)
  end

  defp summary_pressure_rows({source_path, summary}) do
    summary = Encoding.stringify_keys(summary)

    trust_boundary =
      Map.get(summary, "trust_boundary") || get_in(summary, ["provenance", "trust_boundary"])

    summary
    |> Map.get("rows", [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(fn row ->
      row
      |> Encoding.stringify_keys()
      |> put_default_if_present("_source_report_trust_boundary", trust_boundary)
    end)
    |> Enum.map(fn row ->
      row
      |> normalize_pressure_row()
      |> then(&{source_path, &1})
    end)
  end

  def build(row, source_path) do
    event = event(row, source_path)
    contact_id = contact_id(row)

    if is_nil(event) or contact_id in [nil, ""] do
      []
    else
      [
        %{
          "id" =>
            "derived_contact_intent_pressure_#{Branch.fragment(status(row))}_#{Branch.fragment(contact_id)}",
          "label" => "Derived contact-intent pressure #{contact_id}",
          "events" => [event],
          "metadata" =>
            %{
              "derived_source" => source_path,
              "contact_intent_gate_status" => status(row),
              "scheduler_handoff_status" => row["scheduler_handoff_status"],
              "contact_approval_status" => row["approval_status"]
            }
            |> Encoding.compact_map()
        }
      ]
    end
  end

  def status(row) do
    approval_status = ScalarValues.normalized_optional_status(row["approval_status"])

    scheduler_handoff_status =
      ScalarValues.normalized_optional_status(row["scheduler_handoff_status"])

    cond do
      approval_status == "blocked_by_policy" ->
        "blocked_by_policy"

      scheduler_handoff_status in ["missing", "invalid"] ->
        "scheduler_handoff_#{scheduler_handoff_status}"

      row["invalid_activity_input"] == true ->
        "invalid_activity_input"

      true ->
        nil
    end
  end

  def event(row, source_path) do
    pressure_event(row, source_path)
  end

  def identity(row) do
    row = Encoding.stringify_keys(row)
    contact_id = contact_id(row)
    pressure_status = status(row)

    cond do
      contact_id in [nil, ""] -> nil
      pressure_status in [nil, ""] -> nil
      not DownlinkActivityNormalization.downlink?(row) -> nil
      true -> {pressure_status, contact_id}
    end
  end

  defp pressure_event(row, source_path) do
    pressure_status = status(row)

    cond do
      is_nil(pressure_status) ->
        nil

      not DownlinkActivityNormalization.downlink?(row) ->
        nil

      true ->
        contact_id = contact_id(row)

        %{
          "type" => "downlink_completion_gap",
          "scenario_id" => row["scenario_id"] || row["spacecraft_id"],
          "spacecraft_id" => row["spacecraft_id"] || row["scenario_id"],
          "ground_station_id" => ground_station_id(row),
          "required_contacts" => 1,
          "planned_contacts" => 0,
          "required_downlink_mb" => required_downlink_mb(row),
          "planned_downlink_mb" => 0.0,
          "starts_at_s" => ActivityTiming.activity_raw_start(row),
          "ends_at_s" => ActivityTiming.activity_raw_end(row),
          "contact_id" => contact_id,
          "source_activity_id" => contact_id,
          "source_activity_ids" => List.wrap(contact_id),
          "source_window_id" => row["source_window_id"] || get_in(row, ["source_window", "id"]),
          "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
          "approval_status" => ScalarValues.normalized_optional_status(row["approval_status"]),
          "required_operator_action" => row["required_operator_action"],
          "scheduler_handoff_status" =>
            ScalarValues.normalized_optional_status(row["scheduler_handoff_status"]),
          "invalid_scheduler_handoff" => row["invalid_scheduler_handoff"],
          "invalid_scheduler_handoff_reason" => row["invalid_scheduler_handoff_reason"],
          "invalid_activity_input" => row["invalid_activity_input"],
          "invalid_activity_input_reason" => row["invalid_activity_input_reason"],
          "contact_intent_gate_status" => pressure_status,
          "policy_classification" => get_in(row, ["source_policy_decision", "classification"]),
          "policy_bundle_id" => get_in(row, ["source_policy_decision", "policy_bundle_id"]),
          "station_availability" => row["station_availability"],
          "station_contention_status" => row["station_contention_status"],
          "station_calendar_entry_id" => row["station_calendar_entry_id"],
          "station_calendar_provider_id" => row["station_calendar_provider_id"],
          "station_calendar_provider_entry_id" => row["station_calendar_provider_entry_id"],
          "station_calendar_directions" => row["station_calendar_directions"],
          "station_calendar_status" => row["station_calendar_status"],
          "station_calendar_trust_boundary_status" =>
            row["station_calendar_trust_boundary_status"],
          "station_reservation_id" => row["station_reservation_id"],
          "station_reserved_by" => row["station_reserved_by"],
          "station_reservation_status" => row["station_reservation_status"],
          "station_reservation_match_status" => row["station_reservation_match_status"],
          "derivation_reasons" => pressure_reasons(row, pressure_status),
          "feedback_source" => source_path,
          "feedback_scope" => "contact_intent",
          "trust_boundary" => trust_boundary(row)
        }
        |> Encoding.compact_map()
    end
  end

  defp contact_id(row) do
    row["contact_id"] || row["activity_id"] || row["id"]
  end

  defp ground_station_id(row) do
    [
      row["ground_station_id"],
      row["station_id"],
      DownlinkActivityNormalization.nested_ground_station_id(row)
    ]
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  defp required_downlink_mb(row) do
    [
      row["required_downlink_mb"],
      row["estimated_throughput_mb"],
      row["planned_throughput_mb"],
      get_in(row, ["activity_context", "required_downlink_mb"]),
      get_in(row, ["activity_context", "estimated_throughput_mb"]),
      get_in(row, ["activity_context", "planned_throughput_mb"]),
      get_in(row, ["throughput_model", "required_downlink_mb"]),
      get_in(row, ["throughput_model", "estimated_throughput_mb"])
    ]
    |> Enum.map(fn value -> ScalarValues.numeric_or_nil(value) end)
    |> Enum.find(fn value -> is_number(value) and value > 0.0 end)
  end

  defp pressure_reasons(row, pressure_status) do
    [
      "contact_intent_#{pressure_status}",
      row["required_operator_action"],
      row["invalid_scheduler_handoff_reason"],
      row["invalid_activity_input_reason"],
      row["station_availability"],
      row["station_calendar_status"],
      row["station_reservation_match_status"],
      get_in(row, ["source_policy_decision", "classification"])
    ]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  defp trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      get_in(row, ["source_contact_intent", "trust_boundary"]) ||
      get_in(row, ["source_contact_intent", "provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp put_default_if_present(map, _field, value) when value in [nil, "", [], %{}], do: map

  defp put_default_if_present(map, field, value) do
    case Map.get(map, field) do
      existing when existing in [nil, "", [], %{}] -> Map.put(map, field, value)
      _existing -> map
    end
  end

  defp normalize_pressure_row(row) do
    row = Encoding.stringify_keys(row)

    row
    |> ReviewRowSources.contact_intent_row(row)
    |> put_default_if_present("source_policy_decision", row["policy_decision"])
    |> put_default_if_present("scheduler_handoff_status", nested_scheduler_handoff_status(row))
  end

  defp nested_scheduler_handoff_status(row) do
    case Map.get(row, "scheduler_handoff") do
      %{} = scheduler_handoff ->
        scheduler_handoff
        |> Encoding.stringify_keys()
        |> Map.get("status")
        |> ScalarValues.normalized_optional_status()

      _scheduler_handoff ->
        nil
    end
  end
end
