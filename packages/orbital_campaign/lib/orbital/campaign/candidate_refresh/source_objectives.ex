defmodule Orbital.Campaign.CandidateRefresh.SourceObjectives do
  @moduledoc false

  alias Orbital.CampaignEvidence.Families.Collect
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  alias __MODULE__.{
    ContactAllocation,
    ContactContentionResolution,
    LinkCapacity,
    ResourceProjection
  }

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceObjectives.{
    Constraint,
    ObjectiveSatisfaction,
    ObjectiveTradeoff,
    ScoreTerm,
    TimelineDiff
  }

  def objectives(refresh) do
    [
      Map.get(refresh, "objectives", []),
      get_in(refresh, ["mission_state", "objectives"]) || [],
      get_in(refresh, ["accepted_planning_state", "objectives"]) || [],
      source_report_objectives(refresh)
    ]
    |> List.flatten()
    |> Enum.map(&ValueEncoding.stringify_keys/1)
  end

  defp source_report_objectives(refresh) do
    Enum.map(source_report_objective_routes(), fn {source_reports_fun, objectives_fun} ->
      refresh
      |> source_reports_fun.()
      |> then(objectives_fun)
    end)
  end

  defp source_report_objective_routes do
    [
      {&Collect.refresh_reports(:timeline_diff, &1), &TimelineDiff.objectives/1},
      {&Collect.refresh_reports(:objective_satisfaction, &1),
       &ObjectiveSatisfaction.objectives/1},
      {&Collect.refresh_reports(:objective_tradeoff, &1), &ObjectiveTradeoff.objectives/1},
      {&Collect.refresh_reports(:score_term, &1), &ScoreTerm.objectives/1},
      {&Collect.refresh_reports(:constraint, &1), &Constraint.objectives/1},
      {&Collect.refresh_reports(:resource_projection, &1), &ResourceProjection.objectives/1},
      {&Collect.refresh_reports(:contact_contention_resolution, &1),
       &ContactContentionResolution.objectives/1},
      {&Collect.refresh_reports(:contact_allocation, &1), &ContactAllocation.objectives/1},
      {&Collect.refresh_reports(:link_capacity, &1), &LinkCapacity.objectives/1}
    ]
  end
end
