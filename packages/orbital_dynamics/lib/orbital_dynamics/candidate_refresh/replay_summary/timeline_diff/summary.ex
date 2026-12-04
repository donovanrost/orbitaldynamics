defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineDiff.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @duplicate_count_fields ~w(
    duplicate_timeline_identity_count duplicate_source_timeline_identity_count
    duplicate_replacement_timeline_identity_count
  )

  @removed_count_fields ~w(removed_downlink_count removed_observation_count)

  @changed_count_fields ~w(
    changed_downlink_shortfall_count changed_contact_feedback_count changed_observation_count
    changed_observation_quality_feedback_count changed_command_feedback_count
    changed_maneuver_feedback_count
  )

  @map_fields ~w(
    diff_status_counts required_operator_action_counts
    duplicate_timeline_identity_scope_counts source_activity_id_counts
    replacement_activity_id_counts
  )

  @doc "The replay summary's count fields, all read from the diff summary by name."
  def count_fields, do: @duplicate_count_fields ++ @removed_count_fields ++ @changed_count_fields

  def summary(diff_summary, summary_source, replay_scope) do
    counts = Map.new(count_fields(), &{&1, summary_integer(diff_summary, &1)})
    maps = Map.new(@map_fields, &{&1, Map.get(diff_summary, &1, %{})})

    %{
      "model" => "artifact_only_candidate_refresh_timeline_diff_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(diff_summary, "timeline_diff_report.v1"),
      "source_report_count" => summary_integer(diff_summary, "count"),
      "source_report_row_count" => summary_integer(diff_summary, "row_count"),
      "source_report_paths" => Map.get(diff_summary, "paths", []),
      "trust_boundary_status" => Map.get(diff_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(diff_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_diff_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_diff_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(pressure(counts, maps))
    |> Map.merge(counts)
    |> Map.merge(maps)
    |> ValueEncoding.compact_nil_values()
  end

  defp pressure(counts, maps) do
    total = fn fields -> fields |> Enum.map(&Map.fetch!(counts, &1)) |> Enum.sum() end
    present? = &(map_size(Map.fetch!(maps, &1)) > 0)

    removed_count = total.(@removed_count_fields)
    changed_count = total.(@changed_count_fields)

    duplicate_identity =
      total.(@duplicate_count_fields) > 0 or present?.("duplicate_timeline_identity_scope_counts")

    activity_routing =
      present?.("source_activity_id_counts") or present?.("replacement_activity_id_counts")

    operator_review = present?.("required_operator_action_counts")

    %{
      "branch_local_timeline_diff_pressure" =>
        duplicate_identity or removed_count + changed_count > 0 or
          present?.("diff_status_counts") or operator_review or activity_routing,
      "branch_local_duplicate_identity_pressure" => duplicate_identity,
      "branch_local_removed_activity_pressure" => removed_count > 0,
      "branch_local_changed_activity_pressure" => changed_count > 0,
      "branch_local_activity_routing_pressure" => activity_routing,
      "branch_local_operator_review_pressure" => operator_review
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
