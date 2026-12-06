defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.Risk do
  @moduledoc """
  The risk of a candidate_diff provenance summary: candidate-diff pressure.
  """

  @copied ~w(
    assumptions branch_local_invalidated_candidate_pressure
    branch_local_new_candidate_pressure branch_local_semantic_change_pressure
    candidate_diff_candidate_id_counts candidate_diff_changed_field_counts
    candidate_diff_ground_station_counts contract diff_reason_counts
    invalidated_candidate_count invalidated_reason_counts new_candidate_count
    retained_candidate_count semantic_change_reason_counts source_report_count
    source_report_paths source_report_row_count trust_boundaries trust_boundary_status
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [[{true, "branch_local_diff_pressure"}]],
      suppressed_by: {:ref, :candidate_diff_event},
      rows: [
        %{
          name: :candidate_diff,
          copy: @copied,
          fields: %{
            "feedback_scope" => {:const, "candidate_diff"},
            "feedback_source" => {:const, "candidate_source.candidate_diff_replay_summary"},
            "reason" =>
              {:const,
               "candidate source candidate-diff replay reports new, invalidated, semantic-change, candidate-routing, or station-routing pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "candidate_diff_pressure"}
          }
        }
      ]
    }
  end
end
