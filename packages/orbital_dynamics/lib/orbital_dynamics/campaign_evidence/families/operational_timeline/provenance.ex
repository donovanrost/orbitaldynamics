defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.Provenance do
  @moduledoc """
  The provenance stage of the operational timeline family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @feedback_counts ~w(
    contact_feedback_count command_feedback_count maneuver_feedback_count
    observation_feedback_count station_throughput_feedback_count
  )
  @integrity_counts ~w(
    timeline_integrity_issue_count dependency_integrity_issue_count
    exclusivity_integrity_issue_count
  )
  @reservation_counts ~w(
    station_reservation_evidence_row_count station_reservation_expiration_evidence_row_count
  )
  @review_maps ~w(
    operational_kind_counts activity_status_counts approval_status_counts
    required_operator_action_counts scheduler_handoff_status_counts
    timeline_integrity_issue_type_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "operational_timeline_report",
      name: "operational_timeline",
      replay: %{
        contract: "operational_timeline_report.v1",
        assumptions: [
          "operational_feedback_application",
          "timeline_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [
          {:copy,
           Enum.map(@feedback_counts ++ @integrity_counts ++ @reservation_counts, &{&1, :integer}) ++
             Enum.map(["activity_id_counts" | @review_maps], &{&1, :map}) ++
             [{"input_keys", :list}]}
        ],
        flags: [
          {:routing, [{:nonempty_map, "activity_id_counts"}]},
          {:reservation, [{:positive_sum, @reservation_counts}]},
          {"branch_local_operational_timeline_pressure",
           [
             {:positive_sum, @feedback_counts ++ @integrity_counts},
             {:nonempty_list, "input_keys"},
             {:flag, :routing},
             {:flag, :reservation},
             {:any_nonempty_map, @review_maps}
           ]},
          {"branch_local_feedback_pressure", [{:positive_sum, @feedback_counts}]},
          {"branch_local_activity_routing_pressure", [{:flag, :routing}]},
          {"branch_local_integrity_pressure", [{:positive_sum, @integrity_counts}]},
          {"branch_local_station_reservation_pressure", [{:flag, :reservation}]}
        ]
      },
      projection: %{
        prefix: "source_report_operational_timeline_",
        identity: true,
        flags: ~w(
          branch_local_operational_timeline_pressure branch_local_feedback_pressure
          branch_local_activity_routing_pressure branch_local_integrity_pressure
          branch_local_station_reservation_pressure
        ),
        fields:
          Enum.map(
            ~w(operational_kind_counts activity_id_counts activity_status_counts
               approval_status_counts required_operator_action_counts scheduler_handoff_status_counts),
            &{&1, :merge_count_maps}
          )
      }
    }
  end
end
