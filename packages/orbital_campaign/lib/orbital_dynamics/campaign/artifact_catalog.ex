defmodule OrbitalDynamics.Campaign.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_campaign: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.CampaignPlanner.ConstraintReportSpec,
      OrbitalDynamics.CampaignPlanner.ObjectiveSatisfactionReportSpec,
      OrbitalDynamics.CampaignPlanner.ObjectiveTradeoffReportSpec,
      OrbitalDynamics.CampaignPlanner.OptimizerContractSpec,
      OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec,
      OrbitalDynamics.CampaignPlanner.ProposedContactSpec,
      OrbitalDynamics.CampaignPlanner.QualityGateReportSpec,
      OrbitalDynamics.CampaignPlanner.RealizedActivitySpec,
      OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec,
      OrbitalDynamics.CampaignPlanner.RequestLintSpec,
      OrbitalDynamics.CampaignPlanner.ScoreTermReportSpec,
      OrbitalDynamics.CandidateRefresh.CandidateActivitySpec,
      OrbitalDynamics.CandidateRefresh.CandidateDiffReportSpec,
      OrbitalDynamics.CandidateRefresh.CandidateDiffRowSpec,
      OrbitalDynamics.CandidateRefresh.CandidateRefreshExecutionSpec,
      OrbitalDynamics.CandidateRefresh.CandidateRefreshSpec,
      OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec,
      OrbitalDynamics.CandidateRefresh.FreshnessReportSpec,
      OrbitalDynamics.CandidateRefresh.RefreshBudgetReportSpec,
      OrbitalDynamics.CandidateRefresh.RefreshedWindowSpec,
      OrbitalDynamics.CandidateRefresh.RemainingHorizonSpec,
      OrbitalDynamics.CandidateRefresh.SourceWindowLineageSpec,
      OrbitalDynamics.Contracts.CampaignPlanSpec,
      OrbitalDynamics.OperationalReadiness.ExecutionBoundarySummarySpec,
      OrbitalDynamics.OperationalReadiness.GateSummarySpec,
      OrbitalDynamics.OperationalReadiness.ImportEligibilitySummarySpec,
      OrbitalDynamics.OperationalReadiness.QualityGateImportReadinessSummarySpec,
      OrbitalDynamics.OperationalReadiness.QualityGateOperatorTrainingSummarySpec,
      OrbitalDynamics.OperationalReadiness.QualityGateSchemaValidationSummarySpec,
      OrbitalDynamics.OperationalReadiness.QualityGateSummarySpec,
      OrbitalDynamics.OperationalReadiness.QualityGateUnavailableResourceSummarySpec,
      OrbitalDynamics.OperationalReadiness.ReportSpec,
      OrbitalDynamics.OperatorReview.ExecutionReportSpec
    ]
  end

  @doc """
  Recognises campaign plans: the `campaign_plan` wrapper of a study result and the bare plan
  produced by `campaign_planner.v1`. Anything else passes to the next catalogue.
  """
  @impl true
  def infer(artifact, opts) when is_map(artifact) do
    explicit = Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract)

    case artifact do
      _ when explicit == "result_artifact.v2" ->
        :pass

      %{"campaign_plan" => %{} = plan} ->
        {:ok, explicit || "campaign_plan.v2", plan}

      %{"schema_version" => 2, "planner" => "campaign_planner.v1"} when is_nil(explicit) ->
        {:ok, "campaign_plan.v2", artifact}

      _ ->
        :pass
    end
  end

  def infer(_artifact, _opts), do: :pass
end
