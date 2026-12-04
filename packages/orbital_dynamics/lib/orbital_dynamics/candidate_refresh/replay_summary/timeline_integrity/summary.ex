defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineIntegrity.Summary do
  @moduledoc false

  @count_fields ~w(
    timeline_integrity_issue_count timeline_integrity_review_count dependency_issue_count
    exclusivity_issue_count
  )

  @review_fields ~w(
    required_operator_action_counts review_activity_id_counts review_timeline_id_counts
  )

  @dependency_fields ~w(
    missing_dependency_activity_id_counts missing_dependency_timeline_id_counts
    self_dependency_activity_id_counts self_dependency_timeline_id_counts
    dependency_cycle_activity_id_counts dependency_cycle_timeline_id_counts
    dependency_order_violation_activity_id_counts dependency_order_violation_timeline_id_counts
  )

  @exclusivity_fields ~w(
    exclusivity_violation_activity_id_counts exclusivity_violation_timeline_id_counts
    exclusivity_violation_group_counts
  )

  @map_fields ~w(
                timeline_integrity_status_counts timeline_integrity_issue_type_counts
                operator_action_reason_counts
              ) ++ @review_fields ++ @dependency_fields ++ @exclusivity_fields

  def summary(integrity_summary, summary_source, replay_scope) do
    fields =
      Map.merge(
        Map.new(@count_fields, &{&1, summary_integer(integrity_summary, &1)}),
        Map.new(@map_fields, &{&1, Map.get(integrity_summary, &1, %{})})
      )

    %{
      "model" => "artifact_only_candidate_refresh_timeline_integrity_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(integrity_summary, "timeline_integrity_report.v1"),
      "source_report_count" => summary_integer(integrity_summary, "count"),
      "source_report_row_count" => summary_integer(integrity_summary, "row_count"),
      "source_report_paths" => Map.get(integrity_summary, "paths", []),
      "trust_boundary_status" => Map.get(integrity_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(integrity_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_integrity_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_integrity_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> compact_map()
  end

  defp pressure(fields) do
    positive? = &(Map.fetch!(fields, &1) > 0)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    dependency =
      positive?.("dependency_issue_count") or Enum.any?(@dependency_fields, present?)

    exclusivity =
      positive?.("exclusivity_issue_count") or Enum.any?(@exclusivity_fields, present?)

    review = positive?.("timeline_integrity_review_count") or Enum.any?(@review_fields, present?)

    %{
      "branch_local_timeline_integrity_pressure" =>
        positive?.("timeline_integrity_issue_count") or
          present?.("timeline_integrity_status_counts") or
          present?.("timeline_integrity_issue_type_counts") or review or dependency or
          exclusivity,
      "branch_local_timeline_integrity_review_pressure" => review,
      "branch_local_dependency_integrity_pressure" => dependency,
      "branch_local_exclusivity_integrity_pressure" => exclusivity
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

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
