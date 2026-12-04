defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.OperationalTimeline.Summary do
  @moduledoc false

  @feedback_count_fields ~w(
    contact_feedback_count command_feedback_count maneuver_feedback_count
    observation_feedback_count station_throughput_feedback_count
  )

  @integrity_count_fields ~w(
    timeline_integrity_issue_count dependency_integrity_issue_count
    exclusivity_integrity_issue_count
  )

  @reservation_count_fields ~w(
    station_reservation_evidence_row_count station_reservation_expiration_evidence_row_count
  )

  @review_map_fields ~w(
    operational_kind_counts activity_status_counts approval_status_counts
    required_operator_action_counts cadence_import_status_counts
    timeline_integrity_issue_type_counts
  )

  def summary(timeline_summary, summary_source, replay_scope) do
    fields =
      Map.new(
        @feedback_count_fields ++ @integrity_count_fields ++ @reservation_count_fields,
        &{&1, summary_integer(timeline_summary, &1)}
      )
      |> Map.merge(
        Map.new(
          ["activity_id_counts" | @review_map_fields],
          &{&1, Map.get(timeline_summary, &1, %{})}
        )
      )
      |> Map.put("input_keys", Map.get(timeline_summary, "input_keys", []))

    %{
      "model" => "artifact_only_candidate_refresh_operational_timeline_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(timeline_summary, "operational_timeline_report.v1"),
      "source_report_count" => summary_integer(timeline_summary, "count"),
      "source_report_row_count" => summary_integer(timeline_summary, "row_count"),
      "source_report_paths" => Map.get(timeline_summary, "paths", []),
      "trust_boundary_status" => Map.get(timeline_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(timeline_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_operational_timeline_replay_summary",
        "operational_feedback_application" => "not_performed_by_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_operational_timeline_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> compact_map()
  end

  defp pressure(fields) do
    sum = &(&1 |> Enum.map(fn field -> Map.fetch!(fields, field) end) |> Enum.sum())
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    feedback_count = sum.(@feedback_count_fields)
    integrity_count = sum.(@integrity_count_fields)
    reservation = sum.(@reservation_count_fields) > 0
    activity_routing = present?.("activity_id_counts")

    %{
      "branch_local_operational_timeline_pressure" =>
        feedback_count + integrity_count > 0 or Map.fetch!(fields, "input_keys") != [] or
          activity_routing or reservation or Enum.any?(@review_map_fields, present?),
      "branch_local_feedback_pressure" => feedback_count > 0,
      "branch_local_activity_routing_pressure" => activity_routing,
      "branch_local_integrity_pressure" => integrity_count > 0,
      "branch_local_station_reservation_pressure" => reservation
    }
  end

  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(value) do
          {parsed, ""} -> parsed
          _other -> 0
        end

      _other ->
        0
    end
  end

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
