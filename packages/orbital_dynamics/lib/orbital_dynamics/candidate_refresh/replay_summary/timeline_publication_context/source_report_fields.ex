defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublicationContext.SourceReportFields do
  @moduledoc """
  Publication context fields projected from a source-report family (quality gate
  or operational readiness) under `prefix`.
  """

  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @specs [
    {"publication_status_counts", :merge_count_maps},
    {"dependency_impact_status_counts", :merge_count_maps},
    {"publication_authority_counts", :merge_count_maps},
    {"timeline_publication_source_artifact_type_counts", :merge_count_maps},
    {"publication_ids", :merge_string_lists},
    {"source_artifact_ids", :merge_string_lists},
    {"supersedes_artifact_ids", :merge_string_lists},
    {"downstream_product_ids", :merge_string_lists},
    {"invalidated_downstream_product_ids", :merge_string_lists},
    {"downstream_invalidation_reason_counts", :merge_count_maps},
    {"invalidated_downstream_product_ids_by_reason", :merge_string_list_maps},
    {"dependency_impact_row_count", :count},
    {"impacted_dependency_activity_ids", :merge_string_lists},
    {"impacted_dependency_timeline_ids", :merge_string_lists},
    {"impacted_exclusive_with_activity_ids", :merge_string_lists},
    {"impacted_exclusive_with_timeline_ids", :merge_string_lists},
    {"timeline_diff_row_count", :count},
    {"timeline_diff_changed_count", :count},
    {"timeline_diff_review_required_count", :count},
    {"changed_field_counts", :merge_count_maps},
    {"changed_timeline_ids", :merge_string_lists},
    {"review_timeline_ids", :merge_string_lists},
    {"timeline_ids_by_changed_field", :merge_string_list_maps}
  ]

  def source_report_fields(source_reports, family, prefix) do
    specs = Enum.map(@specs, fn {field, operation} -> {field, operation, field} end)
    SourceReportProjection.project(source_reports, family, prefix <> "_", specs)
  end
end
