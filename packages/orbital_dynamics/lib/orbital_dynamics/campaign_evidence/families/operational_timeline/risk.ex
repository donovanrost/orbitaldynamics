defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.Risk do
  @moduledoc """
  The risk of a operational_timeline provenance summary: operational-timeline pressure.
  """

  @copied ~w(
    activity_id_counts activity_status_counts approval_status_counts assumptions
    branch_local_activity_routing_pressure branch_local_feedback_pressure
    branch_local_integrity_pressure branch_local_station_reservation_pressure
    scheduler_handoff_status_counts command_feedback_count contact_feedback_count contract
    dependency_integrity_issue_count exclusivity_integrity_issue_count input_keys
    maneuver_feedback_count observation_feedback_count operational_kind_counts
    required_operator_action_counts source_report_count source_report_paths
    source_report_row_count station_reservation_evidence_row_count
    station_reservation_expiration_evidence_row_count station_throughput_feedback_count
    timeline_integrity_issue_count timeline_integrity_issue_type_counts trust_boundaries
    trust_boundary_status
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_operational_timeline_pressure"}]],
      suppressed_by: {:ref, :operational_timeline_event},
      rows: [
        %{
          name: :operational_timeline,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "operational_timeline"},
            "feedback_source" => {:const, "candidate_source.operational_timeline_replay_summary"},
            "reason" =>
              {:const,
               "candidate source operational-timeline replay reports operational feedback, activity-routing, status, approval, import, integrity, or station-reservation pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "operational_timeline_pressure"}
          }
        }
      ]
    }
  end
end
