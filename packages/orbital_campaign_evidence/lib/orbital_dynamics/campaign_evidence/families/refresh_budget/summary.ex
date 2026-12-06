defmodule OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.Summary do
  @moduledoc """
  The summary declaration of the `refresh_budget_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`).
  """

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{contract: {:constant, "refresh_budget_report.v1"}, trust: :report, counts: false},
      steps: [
        {:put, "row_count", &length/1},
        {:fields,
         [
           {"invalid_candidate_limit_policy_count", :sum_count,
            &if(&1["invalid_candidate_limit_policy"] == true, do: 1, else: 0)},
           {"invalid_candidate_limit_policy_reason_counts", {:or_empty, :count_maps},
            &reason_count/1}
         ] ++
           for(
             field <- ~w(input_candidate_count kept_candidate_count dropped_candidate_count),
             do: {field, :sum_count, field}
           ) ++
           for(
             field <- ~w(kept_candidate_ids dropped_candidate_ids),
             do: {field, {:or_empty, :strings}, &Map.get(&1, field, [])}
           )}
      ]
    }
  end

  defp reason_count(report) do
    case report["invalid_candidate_limit_policy_reason"] do
      reason when reason in [nil, ""] -> nil
      reason -> %{reason => 1}
    end
  end
end
