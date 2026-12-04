defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublication.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @count_fields ~w(
    dependency_impact_row_count timeline_diff_row_count timeline_diff_changed_count
    timeline_diff_review_required_count
  )

  @map_fields ~w(
    source_summary_model_counts source_summary_schema_contract_counts publication_status_counts
    downstream_invalidation_status_counts dependency_impact_status_counts
    publication_authority_counts source_artifact_type_counts changed_field_counts
    timeline_ids_by_changed_field
  )

  # Map fields whose non-map values become `%{}`.
  @coerced_map_fields ~w(
    downstream_invalidation_reason_counts invalidated_downstream_product_ids_by_reason
  )

  @publication_list_fields ~w(
    publication_ids source_artifact_ids supersedes_artifact_ids downstream_product_ids
  )

  @dependency_list_fields ~w(
    impacted_source_activity_ids impacted_source_timeline_ids dependent_activity_ids
    dependent_timeline_ids source_dependent_activity_ids source_dependent_timeline_ids
    replacement_dependent_activity_ids replacement_dependent_timeline_ids
    impacted_dependency_activity_ids impacted_dependency_timeline_ids
    impacted_exclusive_with_activity_ids impacted_exclusive_with_timeline_ids
  )

  @list_fields @publication_list_fields ++
                 @dependency_list_fields ++
                 ~w(invalidated_downstream_product_ids changed_timeline_ids review_timeline_ids)

  def summary(publication_summary, summary_source, replay_scope) do
    row_count = summary_integer(publication_summary, "row_count")

    fields =
      Map.new(@count_fields, &{&1, summary_integer(publication_summary, &1)})
      |> Map.merge(Map.new(@map_fields, &{&1, Map.get(publication_summary, &1, %{})}))
      |> Map.merge(
        Map.new(@coerced_map_fields, &{&1, map_value(Map.get(publication_summary, &1))})
      )
      |> Map.merge(Map.new(@list_fields, &{&1, Map.get(publication_summary, &1, [])}))

    %{
      "model" => "artifact_only_candidate_refresh_timeline_publication_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(publication_summary, "timeline_publication_summary.v1"),
      "source_report_count" => summary_integer(publication_summary, "count"),
      "source_report_row_count" => row_count,
      "source_report_paths" => Map.get(publication_summary, "paths", []),
      "trust_boundary_status" => Map.get(publication_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(publication_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "publication_execution" => "not_performed_by_summary",
        "notification_delivery" => "not_performed_by_summary",
        "operator_authority" => "not_granted_by_timeline_publication_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_publication_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(pressure(fields, row_count))
    |> Map.merge(fields)
    |> ValueEncoding.compact_nil_values()
  end

  defp pressure(fields, row_count) do
    field = &Map.fetch!(fields, &1)
    listed? = &(field.(&1) != [])
    present? = &(map_size(field.(&1)) > 0)
    status_count = &summary_integer(field.(&1), &2)

    dependency =
      field.("dependency_impact_row_count") > 0 or
        Enum.any?(@dependency_list_fields, listed?) or
        status_count.("dependency_impact_status_counts", "review_required") > 0

    changed_field =
      field.("timeline_diff_row_count") + field.("timeline_diff_changed_count") > 0 or
        present?.("changed_field_counts") or listed?.("changed_timeline_ids") or
        present?.("timeline_ids_by_changed_field")

    invalidation =
      listed?.("invalidated_downstream_product_ids") or
        present?.("downstream_invalidation_reason_counts") or
        present?.("invalidated_downstream_product_ids_by_reason") or
        status_count.("downstream_invalidation_status_counts", "invalidated") > 0 or
        status_count.("publication_status_counts", "published_with_downstream_invalidations") > 0

    review =
      field.("timeline_diff_review_required_count") > 0 or listed?.("review_timeline_ids") or
        status_count.("publication_status_counts", "review_required") > 0 or dependency

    publication =
      row_count > 0 or present?.("publication_status_counts") or
        present?.("publication_authority_counts") or present?.("source_artifact_type_counts") or
        Enum.any?(@publication_list_fields, listed?)

    %{
      "branch_local_timeline_publication_pressure" =>
        publication or dependency or changed_field or invalidation or review,
      "branch_local_timeline_publication_dependency_pressure" => dependency,
      "branch_local_timeline_publication_changed_field_pressure" => changed_field,
      "branch_local_timeline_publication_invalidation_pressure" => invalidation,
      "branch_local_timeline_publication_review_pressure" => review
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

  defp map_value(%{} = value), do: value
  defp map_value(_value), do: %{}
end
