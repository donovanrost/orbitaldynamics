defmodule OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.HandoffRows do
  @moduledoc "The Cadence import manifest row of a refresh budget review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("refresh_budget_review", "review_refresh_budget", "present",
          has_import: false
        ) ++
          [
            {"refresh_gate", {:const, "candidate_budget"}},
            {"refresh_gate_status", {:fun, &gate_status/1}},
            {"refresh_budget_overflow_count",
             {:fun,
              fn row ->
                row["dropped_candidate_count"] || length(List.wrap(row["dropped_candidate_ids"]))
              end}}
          ],
      passthrough: [
        "subject_id",
        "branch_id",
        "source",
        "reason",
        "required_operator_action",
        "input_candidate_count",
        "kept_candidate_count",
        "dropped_candidate_count",
        "max_candidate_activities",
        "invalid_candidate_limit_policy",
        "invalid_candidate_limit_policy_reason",
        "source_candidate_limit_policy",
        "selection_order",
        "kept_candidate_ids",
        "dropped_candidate_ids",
        "source_refresh_budget_report"
      ]
    }
  end

  defp gate_status(%{"invalid_candidate_limit_policy" => true}),
    do: "invalid_candidate_limit_policy"

  defp gate_status(_row), do: "candidate_budget_exceeded"
end
