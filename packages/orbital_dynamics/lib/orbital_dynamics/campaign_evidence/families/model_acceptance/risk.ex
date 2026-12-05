defmodule OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.Risk do
  @moduledoc """
  The risk of a model_acceptance provenance summary: review, blocking or unknown-model pressure.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity

  @copied ~w(
    accepted_count blocked_count branch_local_blocking_pressure
    branch_local_review_pressure branch_local_unknown_model_pressure intended_use_counts
    model_count model_ids_by_intended_use model_ids_by_status
    model_ids_by_validation_level review_required_count source_report_count
    source_report_paths source_report_record_count source_report_row_count status_counts
    trust_boundaries trust_boundary_status unknown_model_count validation_level_counts
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_blocking_pressure"},
          {true, "branch_local_unknown_model_pressure"},
          {:positive, "review_required_count"},
          {:positive, "blocked_count"},
          {:positive, "unknown_model_count"}
        ]
      ],
      suppressed_by: {:ref, :model_acceptance},
      rows: [
        %{
          name: :model_acceptance,
          copy: @copied,
          keys: %{
            "intended_uses" => "intended_use_counts",
            "validation_levels" => "validation_level_counts"
          },
          bind: [
            statuses:
              {:union,
               [
                 {:keys, "status_counts"},
                 {:keys, "model_ids_by_status"},
                 {:tokens,
                  [
                    {"blocked_count", "blocked"},
                    {"review_required_count", "review_required"},
                    {"accepted_count", "accepted"}
                  ]}
               ]},
            levels: {:keys, "validation_level_counts"}
          ],
          fields: %{
            "feedback_key" => {:const, "model_acceptance"},
            "feedback_scope" => {:const, "model_acceptance"},
            "feedback_source" => {:const, "candidate_source.model_acceptance_replay_summary"},
            "model_acceptance_status" =>
              {:priority, {:bound, :statuses}, RiskSeverity.priority()},
            "model_acceptance_statuses" => {:bound, :statuses},
            "model_ids" =>
              {:union,
               [
                 {:values, "model_ids_by_status"},
                 {:values, "model_ids_by_validation_level"},
                 {:values, "model_ids_by_intended_use"}
               ]},
            "model_status" => {:priority, {:bound, :statuses}, RiskSeverity.priority()},
            "reason" =>
              {:const,
               "candidate source model-acceptance replay reports review, blocking, or unknown-model pressure"},
            "severity" =>
              {:if_any_in, [{:priority, {:bound, :statuses}, RiskSeverity.priority()}],
               RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "model_acceptance_pressure"},
            "validation_level" => {:priority, {:bound, :levels}, RiskSeverity.priority()}
          }
        }
      ]
    }
  end
end
