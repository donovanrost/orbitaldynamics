defmodule OrbitalDynamics.CampaignEvidence.Families.QualityGate.Summary do
  @moduledoc """
  The summary declaration of the `quality_gate_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` reads the values of one report: from its rows
  when it has any, else from its own aggregate fields.
  """

  alias __MODULE__.Report
  alias Orbital.Lineage.Aggregate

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
    count: "invalid_scheduler_handoff_count",
    count: "current_freshness_count",
    count: "stale_freshness_count",
    count: "unknown_freshness_count",
    count_map: "freshness_status_counts",
    count_map: "import_status_counts",
    count_map: "scheduler_handoff_status_counts",
    ids: "freshness_status_ids",
    ids: "import_status_ids",
    ids: "scheduler_handoff_status_ids",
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

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{contract: {:constant, "quality_gate_report.v1"}, trust: :report, counts: false},
      steps: [
        {:fields,
         [
           {"source_summary_model_counts", :count_maps,
            fn report -> token_count(report, &Report.source_summary_model/1) end},
           {"source_summary_schema_contract_counts", :count_maps,
            fn report -> token_count(report, &Report.source_summary_schema_contract/1) end},
           {"source_artifact_type_counts", :count_maps, {:token, "source_artifact_type"}},
           {"source_readiness_report_count", :sum_count,
            &if(&1["source_readiness_report_id"] in [nil, ""], do: 0, else: 1)},
           {"resource_availability_pressure_count", :sum_count,
            &Report.count(&1, "resource_availability_pressure_count")},
           {"resource_availability_reason_counts", :count_maps,
            &Report.reason_counts(&1, "resource_availability_reason_counts")},
           {"station_availability_reason_counts", :count_maps,
            &Report.station_availability_reason_counts/1},
           {"resource_blocking_dimension_counts", :count_maps,
            &Report.reason_counts(&1, "resource_blocking_dimension_counts")}
         ] ++
           for(
             family <- ~w(resource_availability station_availability unavailable_resource)a,
             do: {"#{family}_reason_ids", :strings, &Report.reason_ids(&1, family)}
           ) ++
           Enum.map(@blocked_contact_fields ++ @readiness_fields, &table_field/1) ++
           status_fields() ++
           Enum.map(@timeline_publication_fields, &table_field/1)}
      ]
    }
  end

  defp status_fields do
    [
      {"readiness_level_counts", :count_maps,
       fn report -> token_count(report, &Report.readiness_level/1) end},
      {"import_classification_counts", :count_maps,
       fn report -> token_count(report, &Report.import_classification/1) end},
      {"status_counts", :count_maps, fn report -> token_count(report, &Report.status/1) end},
      {"row_count", :sum_count, &Report.quality_gate_row_count/1},
      {"gate_count", :sum_count, &Report.gate_count/1},
      {"passed_gate_count", :sum_count, &Report.gate_status_count(&1, "passed")},
      {"review_gate_count", :sum_count, &Report.gate_status_count(&1, "review_required")},
      {"analysis_gate_count", :sum_count, &Report.gate_status_count(&1, "analysis_only")},
      {"analysis_mode_counts", :count_maps, &Report.analysis_mode_counts/1},
      {"blocked_gate_count", :sum_count, &Report.gate_status_count(&1, "blocked")},
      {"gate_status_counts", :count_maps, &Report.gate_status_counts/1},
      {"gate_classification_counts", :count_maps, &Report.gate_classification_counts/1},
      table_field({:id_map, "quality_gate_row_ids_by_classification"}),
      {"quality_gate_ids_by_classification", :string_lists, &gate_ids_by_classification/1},
      table_field({:id_map, "quality_gate_row_ids_by_status"}),
      table_field({:id_map, "quality_gate_ids_by_status"})
    ] ++
      for(
        {field, status} <- @status_gate_id_fields,
        do: {field, {:or_empty, :strings}, &Report.status_gate_ids(&1, status, field)}
      ) ++
      for(
        {field, status} <- @status_row_id_fields,
        do: {field, {:or_empty, :strings}, &Report.status_row_ids(&1, status, field)}
      ) ++
      [
        {"non_passed_gate_count", :sum_count, &Report.non_passed_gate_count/1},
        {"non_passed_gate_ids", {:or_empty, :strings}, &Report.non_passed_gate_ids/1},
        {"non_passed_quality_gate_row_ids", {:or_empty, :strings}, &Report.non_passed_row_ids/1}
      ]
  end

  defp gate_ids_by_classification(report) do
    case Report.id_map(report, "quality_gate_ids_by_classification") do
      map when map_size(map) > 0 -> map
      _map -> Report.id_map(report, "gate_ids_by_classification")
    end
  end

  defp token_count(report, read), do: Aggregate.token_frequencies([read.(report)])

  defp table_field({kind, {field, report_field}}),
    do: {field, merge(kind), reader(kind, report_field)}

  defp table_field({kind, field}), do: {field, merge(kind), reader(kind, field)}

  defp merge(:count), do: :sum_count
  defp merge(:count_map), do: :count_maps
  defp merge(kind) when kind in [:ids, :row_ids], do: {:or_empty, :strings}
  defp merge(kind) when kind in [:id_map, :row_id_map], do: :string_lists

  defp reader(:count, field), do: &Report.count(&1, field)
  defp reader(:count_map, field), do: &Report.count_map(&1, field)
  defp reader(:ids, field), do: &Report.list(&1, field)
  defp reader(:row_ids, field), do: &Report.row_list(&1, field)
  defp reader(:id_map, field), do: &Report.id_map(&1, field)
  defp reader(:row_id_map, field), do: &Report.row_id_map(&1, field)
end
