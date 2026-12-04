defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.OperationalReadiness do
  @moduledoc false
  # Summarizes the `operational_readiness_report.v1` inputs of a candidate refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      merge_string_lists: 1,
      numeric_report_count: 2,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  # Report values counted by value, as {summary field, report field}.
  @value_counts [
    {"source_summary_model_counts", "source_summary_model"},
    {"source_summary_schema_contract_counts", "source_summary_schema_contract"},
    {"source_artifact_type_counts", "source_artifact_type"},
    {"readiness_level_counts", "readiness_level"},
    {"import_classification_counts", "import_classification"},
    {"status_counts", "status"},
    {"execution_boundary_counts", "execution_boundary"},
    {"analysis_mode_source_counts", "analysis_mode_source"}
  ]

  # Reports whose flag has the given value, as {summary field, report field, value}.
  @flag_counts [
    {"handoff_only_count", "handoff_only", true},
    {"execution_allowed_count", "execution_allowed", true},
    {"execution_denied_count", "execution_allowed", false},
    {"cadence_write_allowed_count", "cadence_write_allowed", true},
    {"cadence_write_denied_count", "cadence_write_allowed", false},
    {"operator_authority_granted_count", "operator_authority_granted", true},
    {"operator_authority_denied_count", "operator_authority_granted", false}
  ]

  # Evidence fields, each `{kind, field}` or `{kind, {summary_field, evidence_field}}`:
  # summed counts, merged count maps, sorted ids or merged id lists by key.
  @evidence_fields [
    count: "ready_for_import_count",
    count: "manifest_review_required_count",
    count: "blocked_import_count",
    count: "missing_import_count",
    count: "invalid_cadence_import_count",
    count: "review_required_count",
    count: "current_freshness_count",
    count: "stale_freshness_count",
    count: "unknown_freshness_count",
    count: "schema_validation_pass_count",
    count: "schema_validation_fail_count",
    count: "schema_validation_error_count",
    count: "schema_validation_warning_count",
    count: "schema_validation_remediation_count",
    count: "source_model_limit_count",
    count: "adapter_context_count",
    count: "adapter_trust_boundary_declared_count",
    count: "adapter_trust_boundary_missing_count",
    count: "adapter_trust_boundary_untrusted_count",
    count: "resource_availability_pressure_count",
    count_map: "freshness_status_counts",
    count_map: "schema_validation_status_counts",
    count_map: "import_status_counts",
    count_map: "cadence_import_status_counts",
    count_map: "adapter_boundary_status_counts",
    count_map: "resource_availability_reason_counts",
    count_map: "resource_blocking_dimension_counts",
    count_map: "review_type_counts",
    count_map: "import_action_counts",
    count_map: "source_review_type_counts"
  ]

  @timeline_publication_fields [
    # publication
    count_map: "publication_status_counts",
    count_map: "dependency_impact_status_counts",
    count_map: "publication_authority_counts",
    count_map: "source_artifact_type_counts",
    count_map:
      {"timeline_publication_source_artifact_type_counts", "source_artifact_type_counts"},
    ids: "publication_ids",
    ids: "source_artifact_ids",
    ids: "supersedes_artifact_ids",
    ids: "downstream_product_ids",
    ids: "invalidated_downstream_product_ids",
    # timeline diff
    count: "timeline_diff_row_count",
    count: "timeline_diff_changed_count",
    count: "timeline_diff_review_required_count",
    count_map: "changed_field_counts",
    ids: "changed_timeline_ids",
    ids: "review_timeline_ids",
    id_map: "timeline_ids_by_changed_field",
    # dependency impact
    count: "dependency_impact_row_count",
    ids: "impacted_dependency_activity_ids",
    ids: "impacted_dependency_timeline_ids",
    ids: "impacted_exclusive_with_activity_ids",
    ids: "impacted_exclusive_with_timeline_ids"
  ]

  @gate_counts [
    "passed_gate_count",
    "review_gate_count",
    "analysis_gate_count",
    "blocked_gate_count",
    "non_passed_gate_count"
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    [
      base_fields(sources, reports),
      fields(reports, @evidence_fields),
      gate_fields(reports),
      resource_availability_fields(reports),
      # Compacted on its own: its evidence `source_artifact_type_counts` replaces
      # the reports' source artifact type counts only when there is one.
      reports |> fields(@timeline_publication_fields) |> compact_map()
    ]
    |> Enum.reduce(&Map.merge(&2, &1))
    |> compact_map()
  end

  defp base_fields(sources, reports) do
    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract(reports),
      "count" => length(sources),
      "row_count" => length(sources)
    }
    |> Map.merge(
      Map.new(@value_counts, fn {field, report_field} ->
        {field, count_report_field_values(reports, report_field)}
      end)
    )
    |> Map.merge(%{
      "trust_boundary_status" => source_report_trust_boundary_status(reports),
      "trust_boundaries" => source_report_trust_boundaries(reports),
      "import_eligible_count" => sum_report_count(reports, &Report.import_eligible_count/1),
      "import_ineligible_count" => sum_report_count(reports, &Report.import_ineligible_count/1)
    })
    |> Map.merge(
      Map.new(@flag_counts, fn {field, flag, value} ->
        {field, sum_report_count(reports, &Report.flag_count(&1, flag, value))}
      end)
    )
    |> Map.put("gate_count", sum_report_count(reports, &Report.gate_count/1))
  end

  defp gate_fields(reports) do
    ids = %{
      "gate_ids_by_status" => merge_id_maps(reports, &Report.non_passed_gate_ids_by(&1, :status)),
      "gate_ids_by_classification" =>
        merge_id_maps(reports, &Report.non_passed_gate_ids_by(&1, :classification)),
      "passed_gate_ids" => sorted_ids(reports, &Report.passed_gate_ids/1),
      "review_required_gate_ids" => status_gate_ids(reports, "review_required"),
      "analysis_only_gate_ids" => status_gate_ids(reports, "analysis_only"),
      "blocked_gate_ids" => status_gate_ids(reports, "blocked"),
      "non_passed_gate_ids" => sorted_ids(reports, &Report.non_passed_gate_ids/1)
    }

    counts =
      Map.new(@gate_counts, fn field ->
        {field, sum_report_count(reports, &numeric_report_count(&1, field))}
      end)

    ids
    |> Map.merge(counts)
    |> Map.merge(%{
      "analysis_mode_counts" => merge_counts(reports, &Report.analysis_mode_counts/1),
      "gate_status_counts" => merge_counts(reports, &Report.count_map(&1, "gate_status_counts")),
      "gate_classification_counts" =>
        merge_counts(reports, &Report.count_map(&1, "gate_classification_counts"))
    })
  end

  defp resource_availability_fields(reports) do
    %{
      "resource_availability_reason_ids" => reason_ids(reports, :resource_availability),
      "station_availability_reason_ids" => reason_ids(reports, :station_availability),
      "station_availability_reason_counts" =>
        merge_counts(reports, &Report.station_availability_reason_counts/1),
      "unavailable_resource_reason_ids" => reason_ids(reports, :unavailable_resource)
    }
  end

  # One declared contract is reported as is; several collapse to the family contract.
  defp contract(reports) do
    reports
    |> Enum.map(&Report.contract/1)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "operational_readiness_report.v1"
    end
  end

  # Non-passed gate ids with `status`; reports without gate rows give them as a
  # `<status>_gate_ids` list.
  defp status_gate_ids(reports, status) do
    sorted_ids(reports, &Report.non_passed_gate_ids_for_status(&1, status, "#{status}_gate_ids"))
  end

  defp fields(reports, specs) do
    Map.new(specs, fn
      {kind, {field, evidence_field}} -> {field, evidence_value(reports, kind, evidence_field)}
      {kind, field} -> {field, evidence_value(reports, kind, field)}
    end)
  end

  defp evidence_value(reports, :count, field),
    do: sum_report_count(reports, &Report.evidence_count(&1, field))

  defp evidence_value(reports, :count_map, field),
    do: merge_counts(reports, &Report.evidence_map(&1, field))

  defp evidence_value(reports, :ids, field),
    do: sorted_ids(reports, &Report.evidence_list(&1, field))

  defp evidence_value(reports, :id_map, field),
    do: merge_id_maps(reports, &Report.evidence_map(&1, field))

  defp reason_ids(reports, family),
    do: reports |> Enum.map(&Report.reason_ids(&1, family)) |> merge_string_lists()

  defp merge_counts(reports, counts), do: reports |> Enum.map(counts) |> merge_count_maps()
  defp merge_id_maps(reports, id_map), do: reports |> Enum.map(id_map) |> merge_string_list_maps()
  defp sorted_ids(reports, ids), do: reports |> Enum.flat_map(ids) |> sorted_string_values()
end
