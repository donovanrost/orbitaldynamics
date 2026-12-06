defmodule OrbitalDynamics.CampaignPlanner.OptimizerContractSpec.Checks do
  @moduledoc false

  import Orbital.Artifact.CollectionValidation, only: [expect_list_count_equals: 5]
  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  # Cross-field checks only; everything else is derived by
  # `OrbitalDynamics.CampaignPlanner.OptimizerContractSpec`.
  def validate_semantics(issues, path, contract), do: validate_counts(issues, path, contract)

  defp validate_counts(issues, path, contract) do
    issues
    |> expect_list_count_equals(path, contract, "candidate_count", "candidate_activity_ids")
    |> expect_list_count_equals(
      path,
      contract,
      "selected_activity_count",
      "selected_activity_ids"
    )
    |> expect_list_count_equals(
      path,
      contract,
      "ranked_timeline_count",
      "ranked_scenario_ids"
    )
    |> validate_selected_ids(path, contract)
  end

  defp validate_selected_ids(
         issues,
         path,
         %{"selected_activity_ids" => selected_ids, "candidate_activity_ids" => candidate_ids}
       )
       when is_list(selected_ids) and is_list(candidate_ids) do
    selected_ids
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {id, index}, acc ->
      if id in candidate_ids do
        acc
      else
        [
          error(
            "#{path}.selected_activity_ids[#{index}]",
            "must reference candidate_activity_ids"
          )
          | acc
        ]
      end
    end)
  end

  defp validate_selected_ids(issues, _path, _contract), do: issues
end
