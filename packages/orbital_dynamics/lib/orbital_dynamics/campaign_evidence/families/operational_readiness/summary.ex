defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.Summary do
  @moduledoc """
  The summary declaration of the `operational_readiness_report.v1` reports of a candidate
  refresh (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads the values of one report.
  """

  alias __MODULE__.Report
  alias Orbital.Lineage.Aggregate

  @evidence_kinds %{
    count: {:sum_count, &Report.evidence_count/2},
    count_map: {:count_maps, &Report.evidence_map/2},
    ids: {{:or_empty, :strings}, &Report.evidence_list/2},
    id_map: {:string_lists, &Report.evidence_map/2}
  }

  # Report values counted by value, as {summary field, report field}.
  @value_counts [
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
    {"scheduler_write_allowed_count", "scheduler_write_allowed", true},
    {"scheduler_write_denied_count", "scheduler_write_allowed", false},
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
    count: "invalid_scheduler_handoff_count",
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
    count_map: "scheduler_handoff_status_counts",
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

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{contract: {:derived, "operational_readiness_report.v1"}, trust: :report},
      steps: [
        {:put, "row_count", &length/1},
        {:fields,
         for(
           {field, report_field} <- @value_counts,
           do: {field, :count_maps, {:token, report_field}}
         ) ++
           [
             {"import_eligible_count", :sum_count, &Report.import_eligible_count/1},
             {"import_ineligible_count", :sum_count, &Report.import_ineligible_count/1}
           ] ++
           for(
             {field, flag, value} <- @flag_counts,
             do: {field, :sum_count, &Report.flag_count(&1, flag, value)}
           ) ++
           [{"gate_count", :sum_count, &Report.gate_count/1}] ++
           Aggregate.table(@evidence_fields, @evidence_kinds) ++ gate_fields() ++ reason_fields()},
        # Its evidence `source_artifact_type_counts` replaces the reports' only when there is one.
        {:fields, Aggregate.table(@timeline_publication_fields, @evidence_kinds)}
      ]
    }
  end

  defp gate_fields do
    [
      {"gate_ids_by_status", :string_lists, &Report.non_passed_gate_ids_by(&1, :status)},
      {"gate_ids_by_classification", :string_lists,
       &Report.non_passed_gate_ids_by(&1, :classification)},
      {"passed_gate_ids", {:or_empty, :strings}, &Report.passed_gate_ids/1}
    ] ++
      for(
        status <- ~w(review_required analysis_only blocked),
        do:
          {"#{status}_gate_ids", {:or_empty, :strings},
           &Report.non_passed_gate_ids_for_status(&1, status, "#{status}_gate_ids")}
      ) ++
      [{"non_passed_gate_ids", {:or_empty, :strings}, &Report.non_passed_gate_ids/1}] ++
      for(field <- @gate_counts, do: {field, :sum_count, field}) ++
      [
        {"analysis_mode_counts", :count_maps, &Report.analysis_mode_counts/1},
        {"gate_status_counts", :count_maps, &Report.count_map(&1, "gate_status_counts")},
        {"gate_classification_counts", :count_maps,
         &Report.count_map(&1, "gate_classification_counts")}
      ]
  end

  defp reason_fields do
    for(
      family <- ~w(resource_availability station_availability unavailable_resource)a,
      do: {"#{family}_reason_ids", :strings, &Report.reason_ids(&1, family)}
    ) ++
      [
        {"station_availability_reason_counts", :count_maps,
         &Report.station_availability_reason_counts/1}
      ]
  end
end
