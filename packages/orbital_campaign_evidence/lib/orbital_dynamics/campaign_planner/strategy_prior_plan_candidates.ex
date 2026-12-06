defmodule OrbitalDynamics.CampaignPlanner.StrategyPriorPlanCandidates do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def normalize(prior_plan) do
    prior_plan = Encoding.stringify_keys(prior_plan || %{})

    if v2_repair_artifact?(prior_plan) do
      source_candidates = source_candidate_activities(prior_plan)

      if source_candidates in [nil, []] do
        raise ArgumentError,
              "V3 strategy with a V2 repair artifact requires source_candidate_activities"
      end

      Map.put(prior_plan, "candidate_activities", source_candidates)
    else
      prior_plan
    end
  end

  def source_candidate_activities(prior_plan) do
    candidate_activity_rows(
      prior_plan,
      ["source_candidate_activities", "candidate_activities"]
    )
  end

  def candidate_activities(prior_plan) do
    candidate_activity_rows(
      prior_plan,
      ["candidate_activities", "source_candidate_activities"]
    )
  end

  defp result_artifacts_with_source(prior_plan) do
    SourceEntries.result_artifacts(prior_plan, "prior_plan")
  end

  defp candidate_activity_rows(prior_plan, fields) do
    prior_plan = Encoding.stringify_keys(prior_plan || %{})

    case first_candidate_activity_rows(prior_plan, fields) do
      [] -> result_artifact_candidate_activity_rows(prior_plan, fields)
      rows -> normalize_candidate_activity_rows(rows)
    end
  end

  defp result_artifact_candidate_activity_rows(prior_plan, fields) do
    prior_plan
    |> result_artifacts_with_source()
    |> Enum.flat_map(fn {_source_path, artifact} ->
      artifact
      |> first_candidate_activity_rows(fields)
      |> normalize_candidate_activity_rows()
      |> Enum.map(&SourceEntries.inherit(&1, artifact))
    end)
  end

  defp first_candidate_activity_rows(source, fields) do
    Enum.find_value(fields, [], fn field ->
      rows = candidate_activity_rows(Map.get(source, field))

      if rows == [] do
        nil
      else
        rows
      end
    end)
  end

  defp candidate_activity_rows(rows) when is_list(rows), do: rows
  defp candidate_activity_rows(_rows), do: []

  defp normalize_candidate_activity_rows(rows) do
    Enum.map(rows, &Encoding.stringify_keys/1)
  end

  defp v2_repair_artifact?(prior_plan) do
    Map.get(prior_plan, "schema_version") == 3 or
      Map.get(prior_plan, "planner") == "campaign_planner.v2"
  end
end
