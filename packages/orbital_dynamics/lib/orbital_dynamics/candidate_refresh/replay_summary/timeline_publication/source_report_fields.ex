defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublication.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublication.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_publication_summary"
  @prefix "source_report_timeline_publication_"

  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_timeline_publication_pressure", "branch_local_timeline_publication_pressure"},
    {"branch_local_dependency_pressure", "branch_local_timeline_publication_dependency_pressure"},
    {"branch_local_changed_field_pressure",
     "branch_local_timeline_publication_changed_field_pressure"},
    {"branch_local_invalidation_pressure",
     "branch_local_timeline_publication_invalidation_pressure"},
    {"branch_local_review_pressure", "branch_local_timeline_publication_review_pressure"}
  ]

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"paths", :identity_field, "paths"},
    {"row_count", :identity_count, "row_count"},
    {"source_summary_model_counts", :merge_count_maps, "source_summary_model_counts"},
    {"source_summary_schema_contract_counts", :merge_count_maps,
     "source_summary_schema_contract_counts"},
    {"status_counts", :merge_count_maps, "publication_status_counts"},
    {"downstream_invalidation_status_counts", :merge_count_maps,
     "downstream_invalidation_status_counts"},
    {"downstream_invalidation_reason_counts", :merge_count_maps,
     "downstream_invalidation_reason_counts"},
    {"dependency_impact_status_counts", :merge_count_maps, "dependency_impact_status_counts"},
    {"authority_counts", :merge_count_maps, "publication_authority_counts"},
    {"source_artifact_type_counts", :merge_count_maps, "source_artifact_type_counts"},
    {"ids", :merge_string_lists, "publication_ids"},
    {"source_artifact_ids", :merge_string_lists, "source_artifact_ids"},
    {"supersedes_artifact_ids", :merge_string_lists, "supersedes_artifact_ids"},
    {"downstream_product_ids", :merge_string_lists, "downstream_product_ids"},
    {"invalidated_downstream_product_ids", :merge_string_lists,
     "invalidated_downstream_product_ids"},
    {"invalidated_downstream_product_ids_by_reason", :merge_string_list_maps,
     "invalidated_downstream_product_ids_by_reason"},
    {"dependency_impact_row_count", :count, "dependency_impact_row_count"},
    {"impacted_dependency_activity_ids", :merge_string_lists, "impacted_dependency_activity_ids"},
    {"impacted_dependency_timeline_ids", :merge_string_lists, "impacted_dependency_timeline_ids"},
    {"impacted_exclusive_with_activity_ids", :merge_string_lists,
     "impacted_exclusive_with_activity_ids"},
    {"impacted_exclusive_with_timeline_ids", :merge_string_lists,
     "impacted_exclusive_with_timeline_ids"},
    {"diff_row_count", :count, "timeline_diff_row_count"},
    {"diff_changed_count", :count, "timeline_diff_changed_count"},
    {"diff_review_required_count", :count, "timeline_diff_review_required_count"},
    {"changed_field_counts", :merge_count_maps, "changed_field_counts"},
    {"changed_timeline_ids", :merge_string_lists, "changed_timeline_ids"},
    {"review_timeline_ids", :merge_string_lists, "review_timeline_ids"},
    {"timeline_ids_by_changed_field", :merge_string_list_maps, "timeline_ids_by_changed_field"}
  ]

  @dependency_id_fields for field <- ~w(
                              impacted_source_activity_ids impacted_source_timeline_ids
                              dependent_activity_ids dependent_timeline_ids
                              source_dependent_activity_ids source_dependent_timeline_ids
                              replacement_dependent_activity_ids
                              replacement_dependent_timeline_ids
                            ),
                            do: {field, :merge_string_lists, field}

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_publication_summary",
        "timeline_publication_source_report_provenance_only"
      )

    @pressure_fields
    |> Map.new(fn {suffix, field} -> {@prefix <> suffix, Map.get(summary, field)} end)
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end

  def dependency_id_fields(source_reports) do
    SourceReportProjection.project(source_reports, @family, @prefix, @dependency_id_fields)
  end
end
