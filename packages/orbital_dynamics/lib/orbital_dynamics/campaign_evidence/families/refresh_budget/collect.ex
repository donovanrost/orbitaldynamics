defmodule OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.Collect do
  @moduledoc """
  Refresh budget reports (`refresh_budget_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["refresh_budget_report"])

    counts =
      ~w(input_candidate_count kept_candidate_count dropped_candidate_count max_candidate_activities)

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report, [{:all, [{:contract, [nil, "refresh_budget_report.v1"]}, {:keys, counts}]}]}
        ]
      },
      planner: %{keys: keys, order: :key_major}
    }
  end
end
