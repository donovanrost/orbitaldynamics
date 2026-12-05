defmodule OrbitalDynamics.CampaignEvidence.Families.ObjectiveGap.Risk do
  @moduledoc """
  The risk of a objective_gap provenance summary: objective-gap pressure.
  """

  @copied ~w(
    assumptions branch_local_collection_latency_gap_pressure
    branch_local_downlink_gap_pressure branch_local_objective_status_pressure
    branch_local_routing_pressure branch_local_score_term_pressure
    branch_local_target_gap_pressure collection_counts collection_latency_gap_row_count
    contracts downlink_gap_row_count ground_station_counts
    objective_satisfaction_gap_row_count objective_satisfaction_objective_type_counts
    objective_satisfaction_status_counts
    objective_tradeoff_collection_latency_gap_row_count
    objective_tradeoff_downlink_gap_row_count objective_tradeoff_target_gap_row_count
    routed_gap_signal_count score_term_collection_latency_gap_row_count
    score_term_downlink_gap_row_count score_term_key_counts
    score_term_target_gap_row_count source_activity_id_counts source_report_count
    source_report_paths source_report_row_count target_counts target_gap_row_count
    trust_boundaries trust_boundary_status_counts
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_objective_gap_pressure"}]],
      suppressed_by: {:ref, :objective_gap_event},
      rows: [
        %{
          name: :objective_gap,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "objective_gap"},
            "feedback_source" => {:const, "candidate_source.objective_gap_replay_summary"},
            "reason" =>
              {:const,
               "candidate source objective-gap replay reports downlink, target, collection-latency, status, score-term, or routing pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "objective_gap_pressure"}
          }
        }
      ]
    }
  end
end
