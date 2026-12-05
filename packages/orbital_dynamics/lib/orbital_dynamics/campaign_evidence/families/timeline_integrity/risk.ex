defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.Risk do
  @moduledoc """
  The risk of a timeline_integrity provenance summary: timeline integrity pressure.
  """

  @copied ~w(
    branch_local_dependency_integrity_pressure
    branch_local_exclusivity_integrity_pressure
    branch_local_timeline_integrity_review_pressure dependency_issue_count
    exclusivity_issue_count operator_action_reason_counts
    required_operator_action_counts source_report_count source_report_paths
    source_report_row_count timeline_integrity_issue_count
    timeline_integrity_issue_type_counts timeline_integrity_review_count
    timeline_integrity_status_counts trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_timeline_integrity_pressure"}]],
      suppressed_by: {:ref, :timeline_integrity},
      rows: [
        %{
          name: :timeline_integrity,
          copy: @copied,
          keys: %{
            "dependency_cycle_activity_ids" => "dependency_cycle_activity_id_counts",
            "dependency_cycle_timeline_ids" => "dependency_cycle_timeline_id_counts",
            "dependency_order_violation_activity_ids" =>
              "dependency_order_violation_activity_id_counts",
            "dependency_order_violation_timeline_ids" =>
              "dependency_order_violation_timeline_id_counts",
            "exclusivity_violation_activity_ids" => "exclusivity_violation_activity_id_counts",
            "exclusivity_violation_groups" => "exclusivity_violation_group_counts",
            "exclusivity_violation_timeline_ids" => "exclusivity_violation_timeline_id_counts",
            "missing_dependency_activity_ids" => "missing_dependency_activity_id_counts",
            "missing_dependency_timeline_ids" => "missing_dependency_timeline_id_counts",
            "required_operator_actions" => "required_operator_action_counts",
            "review_activity_ids" => "review_activity_id_counts",
            "review_timeline_ids" => "review_timeline_id_counts",
            "self_dependency_activity_ids" => "self_dependency_activity_id_counts",
            "self_dependency_timeline_ids" => "self_dependency_timeline_id_counts",
            "timeline_integrity_issue_types" => "timeline_integrity_issue_type_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_integrity"},
            "feedback_source" => {:const, "candidate_source.timeline_integrity_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline-integrity replay reports dependency, exclusivity, or operator-review pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_integrity_issue"}
          }
        }
      ]
    }
  end
end
