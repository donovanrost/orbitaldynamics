defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineFeedback.Summary do
  @moduledoc false

  @map_fields ~w(
    status_counts feedback_kind_counts match_strategy_counts activity_id_counts
    cadence_import_status_counts
  )

  @reservation_count_fields ~w(
    station_reservation_evidence_row_count station_reservation_expiration_evidence_row_count
  )

  def summary(feedback_summary, summary_source, replay_scope) do
    fields = fields(feedback_summary)

    %{
      "model" => "artifact_only_candidate_refresh_timeline_feedback_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(feedback_summary, "timeline_feedback_report.v1"),
      "source_report_count" => summary_integer(feedback_summary, "count"),
      "source_report_row_count" => summary_integer(feedback_summary, "row_count"),
      "source_report_paths" => Map.get(feedback_summary, "paths", []),
      "trust_boundary_status" => Map.get(feedback_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(feedback_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_feedback_replay_summary",
        "operational_feedback_application" => "not_performed_by_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_feedback_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> compact_map()
  end

  def pressure_fields(feedback_summary), do: feedback_summary |> fields() |> pressure()

  defp fields(feedback_summary) do
    Map.new(@map_fields, &{&1, Map.get(feedback_summary, &1, %{})})
    |> Map.merge(Map.new(@reservation_count_fields, &{&1, summary_integer(feedback_summary, &1)}))
    |> Map.put("input_keys", Map.get(feedback_summary, "input_keys", []))
  end

  defp pressure(fields) do
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)
    input = Map.fetch!(fields, "input_keys") != []

    reservation =
      @reservation_count_fields |> Enum.map(&Map.fetch!(fields, &1)) |> Enum.sum() > 0

    %{
      "branch_local_timeline_feedback_pressure" =>
        input or Enum.any?(@map_fields, present?) or reservation,
      "branch_local_feedback_input_pressure" => input,
      "branch_local_activity_routing_pressure" => present?.("activity_id_counts"),
      "branch_local_match_review_pressure" => present?.("match_strategy_counts"),
      "branch_local_import_review_pressure" => present?.("cadence_import_status_counts"),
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

  # Unlike the other replay families, strings are parsed without trimming.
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
