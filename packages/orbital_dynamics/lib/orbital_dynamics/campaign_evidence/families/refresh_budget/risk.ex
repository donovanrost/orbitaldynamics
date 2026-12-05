defmodule OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.Risk do
  @moduledoc """
  The risk of a refresh_budget provenance summary: dropped-candidate, invalid-limit or candidate-limit pressure.
  """

  alias Orbital.Lineage.{Flags, Risk}
  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity

  @copied ~w(
    branch_local_budget_pressure branch_local_candidate_limit_applied
    branch_local_dropped_candidate_pressure branch_local_invalid_limit_pressure
    dropped_candidate_count input_candidate_count invalid_candidate_limit_policy_count
    invalid_candidate_limit_policy_reason_counts kept_candidate_count
    source_report_count source_report_paths source_report_row_count trust_boundaries
    trust_boundary_status
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_budget_pressure"},
          {true, "branch_local_dropped_candidate_pressure"},
          {true, "branch_local_invalid_limit_pressure"},
          {true, "branch_local_candidate_limit_applied"},
          {:positive, "dropped_candidate_count"},
          {:positive, "invalid_candidate_limit_policy_count"}
        ]
      ],
      suppressed_by: {:ref, :refresh_budget},
      rows: [
        %{
          name: :refresh_budget,
          copy: @copied,
          bind: [status: {:fun, &limit_status/1}],
          fields: %{
            "candidate_limit_status" => {:bound, :status},
            "dropped_candidate_ids" => {:union, [{:copy, "dropped_candidate_ids"}]},
            "feedback_key" => {:const, "refresh_budget"},
            "feedback_scope" => {:const, "refresh_budget"},
            "feedback_source" => {:const, "candidate_source.refresh_budget_replay_summary"},
            "kept_candidate_ids" => {:union, [{:copy, "kept_candidate_ids"}]},
            "reason" =>
              {:const,
               "candidate source refresh-budget replay reports dropped-candidate, invalid-limit, or candidate-limit pressure"},
            "refresh_budget_status" => {:bound, :status},
            "severity" =>
              {:if_any_in, [{:bound, :status}], RiskSeverity.validation_high(), {:const, "high"},
               {:const, "medium"}},
            "type" => {:const, "refresh_budget_pressure"}
          }
        }
      ]
    }
  end

  defp limit_status(summary) do
    cond do
      Flags.holds?([{:positive, "invalid_candidate_limit_policy_count"}], summary) or
          Risk.keys(summary, "invalid_candidate_limit_policy_reason_counts") != [] ->
        "invalid"

      Flags.holds?([{:positive, "dropped_candidate_count"}], summary) or
          Risk.sorted(Map.get(summary, "dropped_candidate_ids")) != [] ->
        "dropped"

      Map.get(summary, "branch_local_candidate_limit_applied") == true ->
        "limited"

      true ->
        nil
    end
  end
end
