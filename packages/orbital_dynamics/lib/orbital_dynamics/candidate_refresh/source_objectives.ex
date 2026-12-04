defmodule OrbitalDynamics.CandidateRefresh.SourceObjectives do
  @moduledoc false

  alias __MODULE__.{
    Constraint,
    ContactAllocation,
    ContactContentionResolution,
    LinkCapacity,
    ObjectiveSatisfaction,
    ObjectiveTradeoff,
    ResourceProjection,
    ScoreTerm,
    TimelineDiff
  }

  alias OrbitalDynamics.CandidateRefresh.{
    ResultArtifactTrustBoundary,
    ValueEncoding
  }

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactAllocation,
    as: ContactAllocationSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactContentionResolution,
    as: ContactContentionResolutionSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Constraint,
    as: ConstraintSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.LinkCapacity,
    as: LinkCapacitySourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection,
    as: SourceReportCollection

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Objective,
    as: ObjectiveSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Resource,
    as: ResourceSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ScoreTerm,
    as: ScoreTermSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineDiff,
    as: TimelineDiffSourceReports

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
      |> inherited_result_artifact_source_reports(source_reports_fun)
      |> then(objectives_fun)
    end)
  end

  defp source_report_objective_routes do
    [
      {&TimelineDiffSourceReports.reports/3, &TimelineDiff.objectives/1},
      {&ObjectiveSourceReports.objective_satisfaction_reports/3,
       &ObjectiveSatisfaction.objectives/1},
      {&ObjectiveSourceReports.objective_tradeoff_reports/3, &ObjectiveTradeoff.objectives/1},
      {&ScoreTermSourceReports.reports/3, &ScoreTerm.objectives/1},
      {&ConstraintSourceReports.reports/3, &Constraint.objectives/1},
      {&ResourceSourceReports.resource_projection_reports/3, &ResourceProjection.objectives/1},
      {&ContactContentionResolutionSourceReports.reports/3,
       &ContactContentionResolution.objectives/1},
      {&ContactAllocationSourceReports.reports/3, &ContactAllocation.objectives/1},
      {&LinkCapacitySourceReports.reports/3, &LinkCapacity.objectives/1}
    ]
  end

  defp inherited_result_artifact_source_reports(refresh, source_reports_fun) do
    source_reports_fun.(
      refresh,
      &SourceReportCollection.result_artifacts/1,
      &ResultArtifactTrustBoundary.inherit/2
    )
  end
end
