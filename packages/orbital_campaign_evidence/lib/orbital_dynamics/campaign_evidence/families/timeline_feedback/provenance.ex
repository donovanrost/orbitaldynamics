defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.Provenance do
  @moduledoc """
  The provenance stage of the timeline feedback family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @maps ~w(
    status_counts feedback_kind_counts match_strategy_counts activity_id_counts
    scheduler_handoff_status_counts
  )
  @reservation_counts ~w(
    station_reservation_evidence_row_count station_reservation_expiration_evidence_row_count
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_feedback_report",
      name: "timeline_feedback",
      replay: %{
        contract: "timeline_feedback_report.v2",
        assumptions: [
          "operational_feedback_application",
          "timeline_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [
          {:copy,
           Enum.map(@maps, &{&1, :map}) ++
             Enum.map(@reservation_counts, &{&1, :integer}) ++ [{"input_keys", :list}]}
        ],
        flags: [
          {:input, [{:nonempty_list, "input_keys"}]},
          {:reservation, [{:positive_sum, @reservation_counts}]},
          {"branch_local_timeline_feedback_pressure",
           [{:flag, :input}, {:any_nonempty_map, @maps}, {:flag, :reservation}]},
          {"branch_local_feedback_input_pressure", [{:flag, :input}]},
          {"branch_local_activity_routing_pressure", [{:nonempty_map, "activity_id_counts"}]},
          {"branch_local_match_review_pressure", [{:nonempty_map, "match_strategy_counts"}]},
          {"branch_local_import_review_pressure",
           [{:nonempty_map, "scheduler_handoff_status_counts"}]},
          {"branch_local_station_reservation_pressure", [{:flag, :reservation}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_feedback_",
        identity: true,
        flags: ~w(
          branch_local_timeline_feedback_pressure branch_local_feedback_input_pressure
          branch_local_activity_routing_pressure branch_local_match_review_pressure
          branch_local_import_review_pressure branch_local_station_reservation_pressure
        ),
        fields: [
          {"scheduler_handoff_status_counts", :merge_count_maps},
          {"activity_id_counts", :merge_count_maps}
        ]
      }
    }
  end
end
