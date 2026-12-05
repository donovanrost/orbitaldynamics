defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateRejection.Risk do
  @moduledoc """
  The risk of a candidate_rejection provenance summary: rejected, reviewable or invalid candidates.
  """

  @copied ~w(
    branch_local_invalid_input_pressure branch_local_review_pressure
    candidate_rejection_candidate_id_counts candidate_rejection_ground_station_counts
    invalid_candidate_input_count rejected_count rejection_reason_counts
    required_operator_action_counts reviewable_count source_report_count
    source_report_paths source_report_row_count trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [{true, "branch_local_rejection_pressure"}],
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_invalid_input_pressure"},
          {:positive, "rejected_count"}
        ]
      ],
      suppressed_by: {:ref, :candidate_rejection},
      rows: [
        %{
          name: :candidate_rejection,
          copy: @copied,
          keys: %{
            "candidate_ids" => "candidate_rejection_candidate_id_counts",
            "ground_station_ids" => "candidate_rejection_ground_station_counts"
          },
          fields: %{
            "feedback_scope" => {:const, "candidate_rejection"},
            "feedback_source" => {:const, "candidate_source.candidate_rejection_replay_summary"},
            "reason" =>
              {:const,
               "candidate source candidate-rejection replay reports rejected, reviewable, or invalid candidate pressure"},
            "severity" => {:const, "high"},
            "type" => {:const, "candidate_rejection_pressure"}
          }
        }
      ]
    }
  end
end
