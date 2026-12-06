defmodule Orbital.CampaignEvidence.Families.TimelineDiff.Summary do
  @moduledoc """
  The summary declaration of the `timeline_diff_report.v2` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report and its rows.
  """

  alias __MODULE__.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback

  # {summary field, change}: changed-row counts; a timeline diff report's operational feedback
  # source carries them with a "source_" prefix.
  @changed_counts [
    {"changed_downlink_shortfall_count", :changed_downlink_shortfall},
    {"changed_contact_feedback_count", :changed_contact_feedback},
    {"changed_observation_count", :changed_observation},
    {"changed_observation_quality_feedback_count", :changed_observation_quality_feedback},
    {"changed_command_feedback_count", :changed_command_feedback},
    {"changed_maneuver_feedback_count", :changed_maneuver_feedback}
  ]

  @doc "The changed-row counts, as `{summary field, change}`."
  def changed_counts, do: @changed_counts

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:derived, "timeline_diff_report.v2"},
        trust: %{
          row: [],
          report: [{:fun, &OperationalFeedback.source_timeline_diff_trust_boundaries/1}]
        },
        counts: false
      },
      steps: [
        {:fields,
         [
           {"diff_status_counts", :count_maps, &Report.status_counts(&1, "diff_status")},
           {"required_operator_action_counts", :count_maps,
            &Report.status_counts(&1, "required_operator_action")},
           {"source_activity_id_counts", :count_maps, &Report.activity_id_counts(&1, :source)},
           {"replacement_activity_id_counts", :count_maps,
            &Report.activity_id_counts(&1, :replacement)},
           {"duplicate_timeline_identity_scope_counts", :count_maps,
            &Report.duplicate_identity_scope_counts/1},
           {"duplicate_timeline_identity_count", :sum_count, &Report.duplicate_identity_count/1},
           {"duplicate_source_timeline_identity_count", :sum_count,
            &Report.duplicate_identity_count(&1, "source")},
           {"duplicate_replacement_timeline_identity_count", :sum_count,
            &Report.duplicate_identity_count(&1, "replacement")},
           {"row_count", :sum_count, &Report.row_count/1},
           {"removed_downlink_count", :sum_count, &Report.change_count(&1, :removed_downlink)},
           {"removed_observation_count", :sum_count,
            &Report.change_count(&1, :removed_observation)}
         ] ++
           for(
             {field, change} <- @changed_counts,
             do: {field, :sum_count, &Report.change_count(&1, change)}
           )}
      ]
    }
  end
end
