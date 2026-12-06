defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.Risk do
  @moduledoc """
  The risk of a timeline_lifecycle_state provenance summary: timeline lifecycle review pressure.
  """

  @copied ~w(
    duplicate_timeline_identity_count import_action_counts invalid_activity_input_count
    invalid_activity_input_ids required_operator_action_counts review_activity_ids
    review_required_count review_timeline_ids source_report_count source_report_paths
    source_report_row_count trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_lifecycle_review_pressure"}]],
      suppressed_by: {:ref, :timeline_lifecycle_state_review},
      rows: [
        %{
          name: :timeline_lifecycle_state,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "timeline_lifecycle_state"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_lifecycle_state_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline lifecycle replay reports review, duplicate identity, or invalid activity pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_lifecycle_state_review"}
          }
        }
      ]
    }
  end
end
