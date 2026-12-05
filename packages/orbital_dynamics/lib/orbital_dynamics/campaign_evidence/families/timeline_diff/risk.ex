defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.Risk do
  @moduledoc """
  The risk of a timeline_diff provenance summary: timeline-diff pressure.
  """

  @copied ~w(
    assumptions branch_local_activity_routing_pressure
    branch_local_changed_activity_pressure branch_local_duplicate_identity_pressure
    branch_local_operator_review_pressure branch_local_removed_activity_pressure
    changed_command_feedback_count changed_contact_feedback_count
    changed_downlink_shortfall_count changed_maneuver_feedback_count
    changed_observation_count changed_observation_quality_feedback_count contract
    diff_status_counts duplicate_replacement_timeline_identity_count
    duplicate_source_timeline_identity_count duplicate_timeline_identity_count
    duplicate_timeline_identity_scope_counts removed_downlink_count
    removed_observation_count replacement_activity_id_counts
    required_operator_action_counts source_activity_id_counts source_report_count
    source_report_paths source_report_row_count trust_boundaries trust_boundary_status
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_timeline_diff_pressure"}]],
      suppressed_by: {:ref, :timeline_diff_event},
      rows: [
        %{
          name: :timeline_diff,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "timeline_diff"},
            "feedback_source" => {:const, "candidate_source.timeline_diff_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline-diff replay reports duplicate-identity, removed/changed activity, operator-review, or activity-routing pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_diff_pressure"}
          }
        }
      ]
    }
  end
end
