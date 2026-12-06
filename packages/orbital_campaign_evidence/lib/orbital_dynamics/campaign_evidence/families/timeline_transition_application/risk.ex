defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineTransitionApplication.Risk do
  @moduledoc """
  The risk of a timeline_transition_application provenance summary: timeline transition-application pressure.
  """

  @copied ~w(
    application_status_counts duplicate_replacement_timeline_identity_count
    duplicate_source_timeline_identity_count duplicate_timeline_identity_count
    duplicate_timeline_identity_scope_counts preserved_source_count
    recorded_replacement_count required_operator_action_counts review_required_count
    selected_activity_count source_application_count source_report_count
    transition_decision_counts trust_boundaries withheld_review_count
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_timeline_transition_application_pressure"}]],
      suppressed_by: {:ref, :timeline_transition_application},
      rows: [
        %{
          name: :timeline_transition_application,
          copy: @copied,
          keys: %{
            "review_activity_ids" => "review_activity_id_counts",
            "selected_activity_ids" => "selected_activity_id_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_transition_application"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_transition_application_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline transition-application replay reports selected, review, withhold, preserved, or duplicate-identity pressure"},
            "required_operator_actions" =>
              {:keys_except, "required_operator_action_counts", ["none"]},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_transition_application_pressure"}
          }
        }
      ]
    }
  end
end
