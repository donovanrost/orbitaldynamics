defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.Risk do
  @moduledoc """
  The risk of a timeline_activity_precondition provenance summary: timeline activity-precondition pressure.
  """

  @copied ~w(
    blocked_precondition_count blocked_precondition_type_counts
    branch_local_activity_precondition_dependency_pressure
    branch_local_activity_precondition_exclusivity_pressure
    branch_local_activity_precondition_invalid_input_pressure
    branch_local_activity_precondition_review_pressure
    branch_local_activity_precondition_routing_pressure invalid_activity_input_count
    invalid_activity_input_reason_counts precondition_status_counts
    review_precondition_count review_precondition_type_counts source_report_count
    source_report_paths source_report_row_count trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_timeline_activity_precondition_pressure"}]],
      suppressed_by: {:ref, :timeline_precondition},
      rows: [
        %{
          name: :timeline_activity_precondition,
          copy: @copied,
          keys: %{
            "activity_ids" => "activity_id_counts",
            "allow_overlap_values" => "allow_overlap_counts",
            "blocked_precondition_types" => "blocked_precondition_type_counts",
            "dependency_activity_ids" => "dependency_activity_id_counts",
            "dependency_timeline_ids" => "dependency_timeline_id_counts",
            "duplicate_dependency_activity_ids" => "duplicate_dependency_activity_id_counts",
            "duplicate_dependency_timeline_ids" => "duplicate_dependency_timeline_id_counts",
            "duplicate_exclusivity_activity_ids" => "duplicate_exclusivity_activity_id_counts",
            "duplicate_exclusivity_timeline_ids" => "duplicate_exclusivity_timeline_id_counts",
            "exclusive_with_activity_ids" => "exclusive_with_activity_id_counts",
            "exclusive_with_timeline_ids" => "exclusive_with_timeline_id_counts",
            "invalid_activity_input_reasons" => "invalid_activity_input_reason_counts",
            "review_precondition_types" => "review_precondition_type_counts",
            "timeline_ids" => "timeline_id_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "timeline_activity_precondition"},
            "feedback_source" =>
              {:const, "candidate_source.timeline_activity_precondition_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline activity-precondition replay reports blocked, review, dependency, exclusivity, or invalid-input pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "timeline_activity_precondition_review"}
          }
        }
      ]
    }
  end
end
