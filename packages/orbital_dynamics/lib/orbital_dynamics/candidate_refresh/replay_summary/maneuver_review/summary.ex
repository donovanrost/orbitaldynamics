defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ManeuverReview.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @count_fields ~w(
    maneuver_success_feedback_count execution_uncertainty_declared_count
    execution_uncertainty_missing_count
  )

  @map_fields ~w(maneuver_id_counts required_operator_action_counts)

  def summary(maneuver_summary, summary_source, replay_scope) do
    counts = Map.new(@count_fields, &{&1, summary_integer(maneuver_summary, &1)})
    maps = Map.new(@map_fields, &{&1, Map.get(maneuver_summary, &1, %{})})
    input_keys = Map.get(maneuver_summary, "input_keys", [])

    %{
      "model" => "artifact_only_candidate_refresh_maneuver_review_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(maneuver_summary, "maneuver_review_report.v1"),
      "source_report_count" => summary_integer(maneuver_summary, "count"),
      "source_report_row_count" => summary_integer(maneuver_summary, "row_count"),
      "source_report_paths" => Map.get(maneuver_summary, "paths", []),
      "input_keys" => input_keys,
      "trust_boundary_status" => Map.get(maneuver_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(maneuver_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_maneuver_review_replay_summary",
        "maneuver_execution" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_maneuver_review_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(pressure(counts, maps, input_keys))
    |> Map.merge(counts)
    |> Map.merge(maps)
    |> ValueEncoding.compact_nil_values()
  end

  defp pressure(counts, maps, input_keys) do
    success_feedback = counts["maneuver_success_feedback_count"]

    uncertainty =
      counts["execution_uncertainty_declared_count"] +
        counts["execution_uncertainty_missing_count"]

    success_feedback_input? = "maneuver_success_rate" in input_keys
    uncertainty_input? = "maneuver_execution_uncertainty" in input_keys
    routing = map_size(maps["maneuver_id_counts"]) > 0
    action = map_size(maps["required_operator_action_counts"]) > 0

    %{
      "branch_local_maneuver_review_pressure" =>
        success_feedback + uncertainty > 0 or input_keys != [] or routing or action,
      "branch_local_maneuver_feedback_pressure" =>
        success_feedback > 0 or success_feedback_input?,
      "branch_local_maneuver_routing_pressure" => routing,
      "branch_local_maneuver_action_pressure" => action,
      "branch_local_execution_uncertainty_pressure" => uncertainty > 0 or uncertainty_input?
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
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0
end
