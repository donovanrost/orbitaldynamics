defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.Summary do
  @moduledoc """
  The summary declaration of the `timeline_integrity_report.v1` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report and its rows.
  """

  alias __MODULE__.Report

  # {summary and report field, row field}: integrity value counts.
  @value_counts [
    {"timeline_integrity_status_counts", "timeline_integrity_status"},
    {"required_operator_action_counts", "required_operator_action"},
    {"operator_action_reason_counts", "operator_action_reason"}
  ]

  # {summary field, fields naming the id}: review ids, counted once per row.
  @review_id_counts [
    {"review_activity_id_counts", ["review_activity_ids", "activity_id"]},
    {"review_timeline_id_counts", ["review_timeline_ids", "timeline_id"]}
  ]

  # Integrity issue ids: `<id>_counts` counts the values named under `<id>s` and `<id>`.
  @issue_ids ~w(
    missing_dependency_activity_id missing_dependency_timeline_id self_dependency_activity_id
    self_dependency_timeline_id dependency_cycle_activity_id dependency_cycle_timeline_id
    dependency_order_violation_activity_id dependency_order_violation_timeline_id
    exclusivity_violation_activity_id exclusivity_violation_timeline_id exclusivity_violation_group
  )

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "timeline_integrity_report.v1"},
        trust: %{row: [], report: [{:fun, &Report.trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"timeline_integrity_review_count", :sum_count, &Report.review_count/1},
           {"timeline_integrity_issue_count", :sum_count, &Report.issue_count/1},
           {"dependency_issue_count", :sum_count, &Report.issue_class_count(&1, :dependency)},
           {"exclusivity_issue_count", :sum_count, &Report.issue_class_count(&1, :exclusivity)},
           {"timeline_integrity_issue_type_counts", :count_maps, &Report.issue_type_counts/1}
         ] ++
           for(
             {field, row_field} <- @value_counts,
             do: {field, :count_maps, &Report.value_counts(&1, field, row_field)}
           ) ++
           for(
             {field, id_fields} <- @review_id_counts,
             do: {field, :count_maps, &Report.unique_id_counts(&1, id_fields)}
           ) ++
           for(
             id <- @issue_ids,
             do: {id <> "_counts", :count_maps, &Report.id_counts(&1, [id <> "s", id])}
           )}
      ]
    }
  end
end
