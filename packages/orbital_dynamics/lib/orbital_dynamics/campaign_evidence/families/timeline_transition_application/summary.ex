defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineTransitionApplication.Summary do
  @moduledoc """
  The summary declaration of the `timeline_transition_application_report.v2` reports of a
  candidate refresh (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report and
  its application rows.
  """

  alias __MODULE__.Report

  # {summary field, row predicate}: application rows counted. Summary reports carry each count
  # under the same field.
  @outcome_counts [
    {"review_required_count", &Report.review_required?/1},
    {"preserved_source_count", &Report.preserved_source?/1},
    {"recorded_replacement_count", &Report.recorded_replacement?/1},
    {"withheld_review_count", &Report.withheld_review?/1},
    {"duplicate_timeline_identity_count", &Report.duplicate_identity?/1},
    {"duplicate_source_timeline_identity_count", &Report.duplicate_source_identity?/1},
    {"duplicate_replacement_timeline_identity_count", &Report.duplicate_replacement_identity?/1}
  ]

  # {summary field, row field}: application rows counted by value.
  @value_counts [
    {"application_status_counts", "application_status"},
    {"transition_decision_counts", "transition_decision"},
    {"required_operator_action_counts", "required_operator_action"},
    {"duplicate_timeline_identity_scope_counts", "duplicate_timeline_identity_scope"}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:derived, "timeline_transition_application_report.v2"},
        trust: %{row: [], report: [{:fun, &Report.trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.source_row_count/1},
           {"application_count", :sum_count, &Report.application_count/1},
           {"selected_activity_count", :sum_count, &Report.selected_activity_count/1},
           {"selected_activity_id_counts", :count_maps, &Report.selected_activity_id_counts/1},
           {"review_activity_id_counts", :count_maps, &Report.review_activity_id_counts/1},
           {"selected_timeline_integrity_review_count", :sum_count,
            &Report.selected_integrity_review_count/1},
           {"selected_timeline_integrity_issue_count", :sum_count,
            &Report.selected_integrity_issue_count/1},
           {"selected_timeline_integrity_issue_type_counts", :count_maps,
            &Report.selected_integrity_issue_type_counts/1}
         ] ++
           for(
             {field, predicate} <- @outcome_counts,
             do: {field, :sum_count, &Report.count(&1, field, predicate)}
           ) ++
           for(
             {field, row_field} <- @value_counts,
             do: {field, :count_maps, &Report.value_counts(&1, field, row_field)}
           )}
      ]
    }
  end
end
