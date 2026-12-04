defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelinePublication do
  @moduledoc false
  # Summarizes the `timeline_publication_summary.v1` inputs of a candidate refresh.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      numeric_report_count: 2,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  # Summary values counted by value: {summary field, publication summary field}.
  @value_counts [
    {"source_summary_model_counts", "model"},
    {"source_summary_schema_contract_counts", "schema_contract"},
    {"publication_status_counts", "publication_status"},
    {"downstream_invalidation_status_counts", "downstream_invalidation_status"},
    {"dependency_impact_status_counts", "dependency_impact_status"},
    {"publication_authority_counts", "publication_authority"},
    {"source_artifact_type_counts", "source_artifact_type"}
  ]

  @dependency_id_lists [
    "impacted_source_activity_ids",
    "impacted_source_timeline_ids",
    "dependent_activity_ids",
    "dependent_timeline_ids",
    "source_dependent_activity_ids",
    "source_dependent_timeline_ids",
    "replacement_dependent_activity_ids",
    "replacement_dependent_timeline_ids",
    "impacted_dependency_activity_ids",
    "impacted_dependency_timeline_ids",
    "impacted_exclusive_with_activity_ids",
    "impacted_exclusive_with_timeline_ids"
  ]

  @diff_counts [
    "timeline_diff_row_count",
    "timeline_diff_changed_count",
    "timeline_diff_review_required_count"
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    summaries = Enum.map(sources, fn {_path, summary} -> summary end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _summary} -> path end),
      "contract" => "timeline_publication_summary.v1",
      "count" => length(sources),
      "row_count" => length(sources),
      "trust_boundary_status" => source_report_trust_boundary_status(summaries),
      "trust_boundaries" => source_report_trust_boundaries(summaries)
    }

    value_counts =
      Map.new(@value_counts, fn {field, summary_field} ->
        {field, count_report_field_values(summaries, summary_field)}
      end)

    publication_ids = %{
      "publication_ids" => field_values(summaries, "publication_id"),
      "source_artifact_ids" => field_values(summaries, "source_artifact_id"),
      "supersedes_artifact_ids" => list_values(summaries, "supersedes_artifact_ids"),
      "downstream_product_ids" => list_values(summaries, "downstream_product_ids"),
      "invalidated_downstream_product_ids" =>
        list_values(summaries, "invalidated_downstream_product_ids")
    }

    dependency_impact_row_count = sum_count(summaries, "dependency_impact_row_count")
    dependency_ids = Map.new(@dependency_id_lists, &{&1, list_values(summaries, &1)})

    downstream_invalidation = %{
      "downstream_invalidation_reason_counts" =>
        summaries
        |> Enum.map(&Map.get(&1, "downstream_invalidation_reason_counts"))
        |> merge_count_maps(),
      "invalidated_downstream_product_ids_by_reason" =>
        summaries
        |> Enum.map(&Map.get(&1, "invalidated_downstream_product_ids_by_reason"))
        |> merge_string_list_maps()
    }

    diff_counts = Map.new(@diff_counts, &{&1, sum_count(summaries, &1)})

    diff_changes = %{
      "changed_field_counts" =>
        summaries
        |> Enum.map(&Map.get(&1, "changed_field_counts", %{}))
        |> merge_count_maps(),
      "changed_timeline_ids" => list_values(summaries, "changed_timeline_ids"),
      "review_timeline_ids" => list_values(summaries, "review_timeline_ids"),
      "timeline_ids_by_changed_field" =>
        summaries
        |> Enum.map(&Map.get(&1, "timeline_ids_by_changed_field", %{}))
        |> merge_string_list_maps()
    }

    source
    |> Map.merge(value_counts)
    |> Map.merge(publication_ids)
    |> Map.put("dependency_impact_row_count", dependency_impact_row_count)
    |> Map.merge(dependency_ids)
    |> Map.merge(downstream_invalidation)
    |> Map.merge(diff_counts)
    |> Map.merge(diff_changes)
    |> compact_map()
  end

  defp sum_count(summaries, field),
    do: sum_report_count(summaries, &numeric_report_count(&1, field))

  defp field_values(summaries, field) do
    summaries
    |> Enum.map(&Map.get(&1, field))
    |> sorted_string_values()
  end

  defp list_values(summaries, field) do
    summaries
    |> Enum.flat_map(&Map.get(&1, field, []))
    |> sorted_string_values()
  end
end
