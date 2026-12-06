defmodule Orbital.Campaign.ResultArtifactExtension do
  @moduledoc """
  Campaign-side sections of a study result artifact.

  Adds the candidate refresh and campaign plan of a result set whose study
  metadata asks for them, evaluates constraints against the finished artifact,
  and validates artifacts against the full contract catalogue. Registered under
  the `:study_result_artifact_extensions` application environment key.
  """

  @behaviour Orbital.Studies.ResultArtifact.Extension

  alias Orbital.Campaign.Planner, as: CampaignPlanner
  alias Orbital.Campaign.CandidateRefresh
  alias Orbital.Studies.ResultArtifact, as: StudyResultArtifact
  alias Orbital.Campaign.Constraints.ArtifactMetric

  @impl true
  def contribute(:primary, artifact, result_set, opts) do
    generated_at = Keyword.fetch!(opts, :generated_at)

    artifact
    |> maybe_add_candidate_refresh(result_set, generated_at)
    |> maybe_add_campaign_plan(result_set, generated_at)
  end

  def contribute(:evaluation, artifact, _result_set, _opts),
    do: maybe_add_constraint_results(artifact)

  @impl true
  def validate_artifact(artifact, opts), do: Orbital.Artifact.Catalog.validate(artifact, opts)

  defp maybe_add_campaign_plan(
         %{assumptions: %{"study_metadata" => %{"campaign" => campaign}}} = artifact,
         result_set,
         generated_at
       )
       when is_map(campaign) do
    Map.put(
      artifact,
      :campaign_plan,
      CampaignPlanner.build(result_set, campaign: campaign, generated_at: generated_at)
    )
  end

  defp maybe_add_campaign_plan(artifact, _result_set, _generated_at), do: artifact

  defp maybe_add_candidate_refresh(
         %{assumptions: %{"study_metadata" => %{"candidate_refresh" => candidate_refresh}}} =
           artifact,
         result_set,
         generated_at
       )
       when is_map(candidate_refresh) do
    Map.put(
      artifact,
      :candidate_refresh,
      CandidateRefresh.build(result_set,
        candidate_refresh: candidate_refresh,
        generated_at: generated_at
      )
    )
  end

  defp maybe_add_candidate_refresh(artifact, _result_set, _generated_at), do: artifact

  defp maybe_add_constraint_results(
         %{assumptions: %{"study_metadata" => %{"constraints" => constraints}}} = artifact
       )
       when is_list(constraints) do
    {:ok, rows} =
      artifact
      |> StudyResultArtifact.encode_value()
      |> ArtifactMetric.evaluate_all(constraints)

    {:ok, report} =
      artifact
      |> StudyResultArtifact.encode_value()
      |> ArtifactMetric.report(constraints)

    artifact
    |> Map.put(:constraint_results, rows)
    |> Map.put(:constraint_report, report)
  end

  defp maybe_add_constraint_results(artifact), do: artifact
end
