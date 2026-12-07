defmodule Orbital.Campaign.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_campaign: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Campaign.Planner.ConstraintReportSpec,
      Orbital.Campaign.Planner.ObjectiveSatisfactionReportSpec,
      Orbital.Campaign.Planner.ObjectiveTradeoffReportSpec,
      Orbital.Campaign.Planner.OptimizerContractSpec,
      Orbital.Campaign.Planner.PlanSearchTraceSpec,
      Orbital.Campaign.Planner.ProposedContactSpec,
      Orbital.Campaign.Planner.QualityGateReportSpec,
      Orbital.Campaign.Planner.RealizedActivitySpec,
      Orbital.Campaign.Planner.RealizedStateSnapshotSpec,
      Orbital.Campaign.Planner.RequestLintSpec,
      Orbital.Campaign.Planner.ScoreTermReportSpec,
      Orbital.Campaign.CandidateRefresh.CandidateActivitySpec,
      Orbital.Campaign.CandidateRefresh.CandidateDiffReportSpec,
      Orbital.Campaign.CandidateRefresh.CandidateDiffRowSpec,
      Orbital.Campaign.CandidateRefresh.CandidateRefreshExecutionSpec,
      Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec,
      Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec,
      Orbital.Campaign.CandidateRefresh.FreshnessReportSpec,
      Orbital.Campaign.CandidateRefresh.RefreshBudgetReportSpec,
      Orbital.Campaign.CandidateRefresh.RefreshedWindowSpec,
      Orbital.Campaign.CandidateRefresh.RemainingHorizonSpec,
      Orbital.Campaign.CandidateRefresh.SourceWindowLineageSpec,
      Orbital.Campaign.Contracts.CampaignPlanSpec,
      Orbital.Campaign.OperationalReadiness.ExecutionBoundarySummarySpec,
      Orbital.Campaign.OperationalReadiness.GateSummarySpec,
      Orbital.Campaign.OperationalReadiness.ImportEligibilitySummarySpec,
      Orbital.Campaign.OperationalReadiness.QualityGateImportReadinessSummarySpec,
      Orbital.Campaign.OperationalReadiness.QualityGateOperatorTrainingSummarySpec,
      Orbital.Campaign.OperationalReadiness.QualityGateSchemaValidationSummarySpec,
      Orbital.Campaign.OperationalReadiness.QualityGateSummarySpec,
      Orbital.Campaign.OperationalReadiness.QualityGateUnavailableResourceSummarySpec,
      Orbital.Campaign.OperationalReadiness.ReportSpec,
      Orbital.Campaign.OperatorReview.ExecutionReportSpec
    ]
  end

  @doc """
  Recognises campaign plans (the `campaign_plan` wrapper of a study result and the bare plan
  produced by `campaign_planner.v1`), the candidate refresh (the `candidate_refresh` wrapper and the
  bare `candidate_refresh` artifact) and proposed contacts (named by the `scheduler_handoff` of an
  artifact that does not name a registered contract itself). Anything else passes to the next
  catalogue.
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

      %{"candidate_refresh" => %{} = refresh} ->
        {:ok, explicit || "candidate_refresh.v2", refresh}

      %{"schema_version" => 2, "artifact_type" => "candidate_refresh"} when is_nil(explicit) ->
        {:ok, "candidate_refresh.v2", artifact}

      %{"scheduler_handoff" => %{"schema_contract" => "proposed_contact.v2"}}
      when is_nil(explicit) ->
        if names_registered_contract?(artifact),
          do: :pass,
          else: {:ok, "proposed_contact.v2", artifact}

      _ ->
        :pass
    end
  end

  def infer(_artifact, _opts), do: :pass

  defp names_registered_contract?(%{"schema_contract" => name}) when is_binary(name),
    do: Orbital.Artifact.Catalog.fetch(name) != :error

  defp names_registered_contract?(_artifact), do: false
end
