defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineDependencyImpact.Summary do
  @moduledoc false

  # Integer counts copied under their own names.
  @count_fields ~w(
    source_activity_count replacement_activity_count changed_source_activity_count
    changed_source_timeline_count dependent_activity_count source_dependent_activity_count
    replacement_dependent_activity_count
  )

  # Count maps copied as-is, defaulting to `%{}`.
  @map_fields ~w(
    dependency_impact_status_counts dependency_impact_scope_counts
    required_operator_action_counts impacted_source_activity_id_counts
    impacted_source_timeline_id_counts impacted_dependency_activity_id_counts
    impacted_dependency_timeline_id_counts impacted_exclusive_activity_id_counts
    impacted_exclusive_timeline_id_counts dependent_activity_id_counts
    dependent_timeline_id_counts
  )

  def summary(impact_summary, summary_source, replay_scope) do
    row_count = summary_integer(impact_summary, "row_count")
    counts = Map.new(@count_fields, &{&1, summary_integer(impact_summary, &1)})
    fields = Map.new(@map_fields, &{&1, Map.get(impact_summary, &1, %{})})

    %{
      "model" => "artifact_only_candidate_refresh_timeline_dependency_impact_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(
          impact_summary,
          "timeline_dependency_impact_summary.v1"
        ),
      "source_report_count" => summary_integer(impact_summary, "count"),
      "source_report_row_count" => row_count,
      "source_report_paths" => Map.get(impact_summary, "paths", []),
      "trust_boundary_status" => Map.get(impact_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(impact_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_dependency_impact_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_dependency_impact_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(counts)
    |> Map.merge(fields)
    |> Map.merge(pressure(row_count, counts, fields))
    |> compact_map()
  end

  defp pressure(row_count, counts, fields) do
    count = &Map.fetch!(counts, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    changed_source =
      count.("changed_source_activity_count") + count.("changed_source_timeline_count") > 0 or
        present?.("impacted_source_activity_id_counts") or
        present?.("impacted_source_timeline_id_counts")

    dependency =
      present?.("impacted_dependency_activity_id_counts") or
        present?.("impacted_dependency_timeline_id_counts")

    exclusivity =
      present?.("impacted_exclusive_activity_id_counts") or
        present?.("impacted_exclusive_timeline_id_counts")

    dependent_activity =
      count.("dependent_activity_count") + count.("source_dependent_activity_count") +
        count.("replacement_dependent_activity_count") > 0 or
        present?.("dependent_activity_id_counts") or present?.("dependent_timeline_id_counts")

    review =
      summary_integer(fields["dependency_impact_status_counts"], "review_required") > 0 or
        fields["required_operator_action_counts"] |> Map.delete("none") |> map_size() > 0

    %{
      "branch_local_timeline_dependency_impact_pressure" =>
        row_count > 0 or changed_source or dependency or exclusivity or dependent_activity or
          review or count.("source_activity_count") + count.("replacement_activity_count") > 0 or
          present?.("dependency_impact_status_counts") or
          present?.("dependency_impact_scope_counts"),
      "branch_local_changed_source_pressure" => changed_source,
      "branch_local_dependency_pressure" => dependency,
      "branch_local_exclusivity_pressure" => exclusivity,
      "branch_local_dependent_activity_pressure" => dependent_activity,
      "branch_local_operator_review_pressure" => review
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
