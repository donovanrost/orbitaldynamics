defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.QualityGate do
  @moduledoc false
  # Summarizes the `quality_gate_report.v1` inputs of a candidate refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      count_source_report_values: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      merge_string_lists: 1,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  # Field tables, each `{kind, field}` or `{kind, {summary_field, report_field}}`:
  #   count       report count, summed over the report's rows when it has any
  #   count_map   report count map, merged over the report's rows when it has any
  #   ids         report id list
  #   row_ids     report id list, joined over the report's rows when it has any
  #   id_map      report id lists by key
  #   row_id_map  report id lists by key, merged over the report's rows when it has any

  @blocked_contact_fields [
    id_map: "blocked_contact_ids_by_blocking_dimension",
    id_map: "blocked_contact_ids_by_spacecraft_id",
    id_map: "blocked_contact_ids_by_status"
  ]

  @readiness_fields [
    # adapter boundaries
    count: "adapter_context_count",
    count: "adapter_trust_boundary_declared_count",
    count: "adapter_trust_boundary_missing_count",
    count: "adapter_trust_boundary_untrusted_count",
    count_map: "adapter_boundary_status_counts",
    # import readiness
    count: "ready_for_import_count",
    count: "manifest_review_required_count",
    count: "blocked_import_count",
    count: "missing_import_count",
    count: "invalid_cadence_import_count",
    count: "current_freshness_count",
    count: "stale_freshness_count",
    count: "unknown_freshness_count",
    count_map: "freshness_status_counts",
    count_map: "import_status_counts",
    count_map: "cadence_import_status_counts",
    ids: "freshness_status_ids",
    ids: "import_status_ids",
    ids: "cadence_import_status_ids",
    ids: "stale_or_unknown_freshness_quality_gate_row_ids",
    ids: "import_preparation_quality_gate_row_ids",
    ids: "blocked_import_quality_gate_row_ids",
    ids: "import_readiness_gate_ids",
    # operator training
    count: "operator_training_requirement_count",
    count_map: "operator_training_requirement_counts",
    ids: "operator_training_requirement_ids",
    ids: "required_operator_roles",
    ids: "required_training_ids",
    ids: "required_certification_ids",
    ids: "required_qualification_ids",
    ids: "review_only_quality_gate_row_ids",
    ids: "operator_training_gate_ids",
    # schema validation
    count: "schema_validation_pass_count",
    count: "schema_validation_fail_count",
    count: "schema_validation_error_count",
    count: "schema_validation_warning_count",
    count: "schema_validation_remediation_count",
    count_map: "schema_validation_status_counts",
    ids: "schema_validation_status_ids",
    ids: "failed_schema_validation_quality_gate_row_ids",
    ids: "schema_validation_gate_ids"
  ]

  @timeline_publication_fields [
    # publication
    count_map: "publication_status_counts",
    count_map: "publication_authority_counts",
    count_map:
      {"timeline_publication_source_artifact_type_counts", "source_artifact_type_counts"},
    row_ids: "publication_ids",
    row_ids: "source_artifact_ids",
    row_ids: "supersedes_artifact_ids",
    row_ids: "downstream_product_ids",
    row_ids: "invalidated_downstream_product_ids",
    # dependency impact
    count_map: "dependency_impact_status_counts",
    count: "dependency_impact_row_count",
    row_ids: "impacted_dependency_activity_ids",
    row_ids: "impacted_dependency_timeline_ids",
    row_ids: "impacted_exclusive_with_activity_ids",
    row_ids: "impacted_exclusive_with_timeline_ids",
    # timeline diff
    count: "timeline_diff_row_count",
    count: "timeline_diff_changed_count",
    count: "timeline_diff_review_required_count",
    count_map: "changed_field_counts",
    row_ids: "changed_timeline_ids",
    row_ids: "review_timeline_ids",
    row_id_map: "timeline_ids_by_changed_field"
  ]

  # {summary field, status} for gate ids, then for quality gate row ids. Reports
  # without an ids-by-status map give them as a list under the summary field.
  @status_gate_id_fields [
    {"passed_gate_ids", "passed"},
    {"review_required_gate_ids", "review_required"},
    {"analysis_only_gate_ids", "analysis_only"},
    {"blocked_gate_ids", "blocked"}
  ]

  @status_row_id_fields [
    {"review_required_quality_gate_row_ids", "review_required"},
    {"blocked_quality_gate_row_ids", "blocked"},
    {"ready_quality_gate_row_ids", "passed"},
    {"analysis_only_quality_gate_row_ids", "analysis_only"}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    [
      source_fields(sources, reports),
      resource_availability_fields(reports),
      fields(reports, @readiness_fields),
      status_fields(reports),
      fields(reports, @timeline_publication_fields)
    ]
    |> Enum.reduce(&Map.merge(&2, &1))
    |> compact_map()
  end

  defp source_fields(sources, reports) do
    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "quality_gate_report.v1",
      "count" => length(sources),
      "trust_boundary_status" => source_report_trust_boundary_status(reports),
      "trust_boundaries" => source_report_trust_boundaries(reports),
      "source_summary_model_counts" => value_counts(reports, &Report.source_summary_model/1),
      "source_summary_schema_contract_counts" =>
        value_counts(reports, &Report.source_summary_schema_contract/1),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type"),
      "source_readiness_report_count" =>
        reports
        |> Enum.map(&Map.get(&1, "source_readiness_report_id"))
        |> Enum.reject(&(&1 in [nil, ""]))
        |> length()
    }
  end

  defp resource_availability_fields(reports) do
    %{
      "resource_availability_pressure_count" =>
        sum_report_count(reports, &Report.count(&1, "resource_availability_pressure_count")),
      "resource_availability_reason_counts" =>
        merge_counts(reports, &Report.reason_counts(&1, "resource_availability_reason_counts")),
      "station_availability_reason_counts" =>
        merge_counts(reports, &Report.station_availability_reason_counts/1),
      "resource_blocking_dimension_counts" =>
        merge_counts(reports, &Report.reason_counts(&1, "resource_blocking_dimension_counts")),
      "resource_availability_reason_ids" => reason_ids(reports, :resource_availability),
      "station_availability_reason_ids" => reason_ids(reports, :station_availability),
      "unavailable_resource_reason_ids" => reason_ids(reports, :unavailable_resource)
    }
    |> Map.merge(fields(reports, @blocked_contact_fields))
  end

  defp status_fields(reports) do
    %{
      "readiness_level_counts" => value_counts(reports, &Report.readiness_level/1),
      "import_classification_counts" => value_counts(reports, &Report.import_classification/1),
      "status_counts" => value_counts(reports, &Report.status/1),
      "row_count" => sum_report_count(reports, &Report.quality_gate_row_count/1),
      "gate_count" => sum_report_count(reports, &Report.gate_count/1),
      "passed_gate_count" => sum_report_count(reports, &Report.gate_status_count(&1, "passed")),
      "review_gate_count" =>
        sum_report_count(reports, &Report.gate_status_count(&1, "review_required")),
      "analysis_gate_count" =>
        sum_report_count(reports, &Report.gate_status_count(&1, "analysis_only")),
      "analysis_mode_counts" => merge_counts(reports, &Report.analysis_mode_counts/1),
      "blocked_gate_count" => sum_report_count(reports, &Report.gate_status_count(&1, "blocked")),
      "gate_status_counts" => merge_counts(reports, &Report.gate_status_counts/1),
      "gate_classification_counts" => merge_counts(reports, &Report.gate_classification_counts/1),
      "quality_gate_row_ids_by_classification" =>
        field_value(reports, :id_map, "quality_gate_row_ids_by_classification"),
      "quality_gate_ids_by_classification" =>
        merge_id_maps(reports, &gate_ids_by_classification/1),
      "quality_gate_row_ids_by_status" =>
        field_value(reports, :id_map, "quality_gate_row_ids_by_status"),
      "quality_gate_ids_by_status" => field_value(reports, :id_map, "quality_gate_ids_by_status")
    }
    |> Map.merge(
      Map.new(@status_gate_id_fields, fn {field, status} ->
        {field, sorted_ids(reports, &Report.status_gate_ids(&1, status, field))}
      end)
    )
    |> Map.merge(
      Map.new(@status_row_id_fields, fn {field, status} ->
        {field, sorted_ids(reports, &Report.status_row_ids(&1, status, field))}
      end)
    )
    |> Map.merge(%{
      "non_passed_gate_count" => sum_report_count(reports, &Report.non_passed_gate_count/1),
      "non_passed_gate_ids" => sorted_ids(reports, &Report.non_passed_gate_ids/1),
      "non_passed_quality_gate_row_ids" => sorted_ids(reports, &Report.non_passed_row_ids/1)
    })
  end

  defp gate_ids_by_classification(report) do
    case Report.id_map(report, "quality_gate_ids_by_classification") do
      map when map_size(map) > 0 -> map
      _map -> Report.id_map(report, "gate_ids_by_classification")
    end
  end

  defp fields(reports, specs) do
    Map.new(specs, fn
      {kind, {field, report_field}} -> {field, field_value(reports, kind, report_field)}
      {kind, field} -> {field, field_value(reports, kind, field)}
    end)
  end

  defp field_value(reports, :count, field),
    do: sum_report_count(reports, &Report.count(&1, field))

  defp field_value(reports, :count_map, field),
    do: merge_counts(reports, &Report.count_map(&1, field))

  defp field_value(reports, :ids, field), do: sorted_ids(reports, &Report.list(&1, field))
  defp field_value(reports, :row_ids, field), do: sorted_ids(reports, &Report.row_list(&1, field))
  defp field_value(reports, :id_map, field), do: merge_id_maps(reports, &Report.id_map(&1, field))

  defp field_value(reports, :row_id_map, field),
    do: merge_id_maps(reports, &Report.row_id_map(&1, field))

  defp reason_ids(reports, family),
    do: reports |> Enum.map(&Report.reason_ids(&1, family)) |> merge_string_lists()

  defp merge_counts(reports, counts), do: reports |> Enum.map(counts) |> merge_count_maps()
  defp merge_id_maps(reports, id_map), do: reports |> Enum.map(id_map) |> merge_string_list_maps()
  defp sorted_ids(reports, ids), do: reports |> Enum.flat_map(ids) |> sorted_string_values()

  defp value_counts(reports, value),
    do: reports |> Enum.map(value) |> count_source_report_values()
end
