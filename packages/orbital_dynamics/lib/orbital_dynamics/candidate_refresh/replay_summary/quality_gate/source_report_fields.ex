defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.QualityGate.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.QualityGate.Summary
  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublicationContext
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  @family "quality_gate_report"
  @prefix "source_report_quality_gate_"

  # Output suffixes, equal to the replay-summary and timeline-publication field names.
  @pressure_fields ~w(
    branch_local_review_pressure branch_local_import_pressure branch_local_resource_pressure
    branch_local_timeline_publication_pressure
    branch_local_timeline_publication_dependency_pressure
    branch_local_timeline_publication_changed_field_pressure
    branch_local_timeline_publication_invalidation_pressure
    branch_local_timeline_publication_review_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"readiness_level_counts", :merge_count_maps, "readiness_level_counts"},
    {"import_classification_counts", :merge_count_maps, "import_classification_counts"},
    {"status_counts", :merge_count_maps, "status_counts"},
    {"gate_count", :count, "gate_count"},
    {"passed_gate_count", :count, "passed_gate_count"},
    {"review_gate_count", :count, "review_gate_count"},
    {"analysis_gate_count", :count, "analysis_gate_count"},
    {"analysis_mode_counts", :merge_count_maps, "analysis_mode_counts"},
    {"blocked_gate_count", :count, "blocked_gate_count"},
    {"gate_status_counts", :merge_count_maps, "gate_status_counts"},
    {"gate_classification_counts", :merge_count_maps, "gate_classification_counts"},
    {"ready_for_import_count", :count, "ready_for_import_count"},
    {"manifest_review_required_count", :count, "manifest_review_required_count"},
    {"blocked_import_count", :count, "blocked_import_count"},
    {"missing_import_count", :count, "missing_import_count"},
    {"invalid_cadence_import_count", :count, "invalid_cadence_import_count"},
    {"freshness_status_counts", :merge_count_maps, "freshness_status_counts"},
    {"freshness_status_ids", :merge_string_lists, "freshness_status_ids"},
    {"schema_validation_status_counts", :merge_count_maps, "schema_validation_status_counts"},
    {"schema_validation_status_ids", :merge_string_lists, "schema_validation_status_ids"},
    {"failed_schema_validation_quality_gate_row_ids", :merge_string_lists,
     "failed_schema_validation_quality_gate_row_ids"},
    {"schema_validation_gate_ids", :merge_string_lists, "schema_validation_gate_ids"},
    {"import_status_counts", :merge_count_maps, "import_status_counts"},
    {"import_status_ids", :merge_string_lists, "import_status_ids"},
    {"cadence_import_status_counts", :merge_count_maps, "cadence_import_status_counts"},
    {"cadence_import_status_ids", :merge_string_lists, "cadence_import_status_ids"},
    {"source_summary_model_counts", :merge_count_maps, "source_summary_model_counts"},
    {"source_summary_schema_contract_counts", :merge_count_maps,
     "source_summary_schema_contract_counts"},
    {"source_artifact_type_counts", :merge_count_maps, "source_artifact_type_counts"},
    {"quality_gate_row_ids_by_status", :merge_string_list_maps, "quality_gate_row_ids_by_status"},
    {"quality_gate_ids_by_status", :merge_string_list_maps, "quality_gate_ids_by_status"},
    {"stale_or_unknown_freshness_quality_gate_row_ids", :merge_string_lists,
     "stale_or_unknown_freshness_quality_gate_row_ids"},
    {"import_preparation_quality_gate_row_ids", :merge_string_lists,
     "import_preparation_quality_gate_row_ids"},
    {"blocked_import_quality_gate_row_ids", :merge_string_lists,
     "blocked_import_quality_gate_row_ids"},
    {"import_readiness_gate_ids", :merge_string_lists, "import_readiness_gate_ids"},
    {"adapter_boundary_status_counts", :merge_count_maps, "adapter_boundary_status_counts"},
    {"resource_availability_pressure_count", :count, "resource_availability_pressure_count"},
    {"resource_availability_reason_counts", :merge_count_maps,
     "resource_availability_reason_counts"},
    {"resource_availability_reason_ids", :merge_string_lists, "resource_availability_reason_ids"},
    {"station_availability_reason_ids", :merge_string_lists, "station_availability_reason_ids"},
    {"station_availability_reason_counts", :merge_count_maps,
     "station_availability_reason_counts"},
    {"unavailable_resource_reason_ids", :merge_string_lists, "unavailable_resource_reason_ids"},
    {"resource_blocking_dimension_counts", :merge_count_maps,
     "resource_blocking_dimension_counts"},
    {"blocked_contact_ids_by_blocking_dimension", :merge_string_list_maps,
     "blocked_contact_ids_by_blocking_dimension"},
    {"blocked_contact_ids_by_spacecraft_id", :merge_string_list_maps,
     "blocked_contact_ids_by_spacecraft_id"},
    {"blocked_contact_ids_by_status", :merge_string_list_maps, "blocked_contact_ids_by_status"},
    {"source_readiness_report_count", :count, "source_readiness_report_count"}
  ]

  def source_report_summary_fields(refresh_or_artifact, source_reports) do
    quality_gate_summary =
      SourceReportSummary.branch_family(
        refresh_or_artifact,
        @family,
        &OrbitalDynamics.CampaignEvidence.Families.Summary.input_provenance/1
      ) ||
        Map.get(source_reports, @family, %{})

    pressure =
      quality_gate_summary
      |> TimelinePublicationContext.fields(false)
      |> Map.merge(Summary.pressure_fields(quality_gate_summary))

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(pressure, &1)})
    |> Map.merge(source_report_fields(source_reports))
  end

  def source_report_fields(source_reports) do
    source_reports
    |> SourceReportProjection.project(@family, @prefix, @summary_fields)
    |> Map.merge(
      Map.new(Summary.status_row_id_fields(), fn {field, status} ->
        {@prefix <> field, status_row_ids(source_reports, status, field)}
      end)
    )
    |> compact_map()
  end

  # Unlike :merge_string_lists, an empty result stays [] while the family is present.
  defp status_row_ids(source_reports, status, fallback_field) do
    if Map.has_key?(source_reports, @family) do
      source_reports
      |> Map.take([@family])
      |> Map.values()
      |> Enum.flat_map(&Summary.status_row_ids(&1, status, fallback_field))
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.map(&to_string/1)
      |> Enum.uniq()
      |> Enum.sort()
    end
  end

  defp compact_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
