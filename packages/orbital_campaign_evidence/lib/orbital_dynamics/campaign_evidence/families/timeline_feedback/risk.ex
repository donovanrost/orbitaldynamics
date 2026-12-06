defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.Risk do
  @moduledoc """
  The risk of a timeline_feedback provenance summary: timeline-feedback pressure.
  """

  @copied ~w(
    activity_id_counts assumptions branch_local_activity_routing_pressure
    branch_local_feedback_input_pressure branch_local_import_review_pressure
    branch_local_match_review_pressure branch_local_station_reservation_pressure
    scheduler_handoff_status_counts contract feedback_kind_counts input_keys
    match_strategy_counts source_report_count source_report_paths
    source_report_row_count station_reservation_evidence_row_count
    station_reservation_expiration_evidence_row_count status_counts trust_boundaries
    trust_boundary_status
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_timeline_feedback_pressure"}]],
      suppressed_by: {:ref, :timeline_feedback_event},
      rows: [
        %{
          name: :timeline_feedback,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "timeline_feedback"},
            "feedback_source" => {:const, "candidate_source.timeline_feedback_replay_summary"},
            "reason" =>
              {:const,
               "candidate source timeline-feedback replay reports feedback input, status, match, import, activity-routing, or station-reservation pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "timeline_feedback_pressure"}
          }
        }
      ]
    }
  end
end
