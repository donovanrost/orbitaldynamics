defmodule OrbitalDynamics.CampaignPlanner.OperatorReviewSourceReports do
  @moduledoc false

  # Operator review packages (direct maps or lists of maps, and embedded in
  # result artifacts) and the review and operational feedback rows they
  # carry. Mission state result artifacts are read from the mission state as
  # given.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection
  alias __MODULE__.{Rows, SourceMetadata}

  @keys ["source_operator_review_package", "operator_review_package"]

  def operator_review_packages(mission_state) do
    direct(mission_state, @keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @keys)
  end

  def prior_plan_operator_review_packages(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)
    artifacts = Collection.result_artifacts(prior_plan, "prior_plan")

    Collection.direct_artifacts(prior_plan, "prior_plan", ["operator_review_package"]) ++
      Enum.flat_map(artifacts, fn {artifact, path} ->
        Collection.artifact_reports(artifact, path, @keys)
      end)
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @keys, do: {key, &direct(&1, [key])})
    )
  end

  defdelegate pressure_rows_with_source(packages_with_sources), to: Rows
  defdelegate rows(packages_with_sources), to: Rows
  defdelegate all_operational_feedback_rows(packages_with_sources), to: Rows
  defdelegate operational_feedback_rows(packages_with_sources), to: Rows
  defdelegate source_operational_feedback_metadata(packages_with_sources), to: SourceMetadata

  defdelegate source_metadata_from_packages(packages_with_sources, source_report_contract),
    to: SourceMetadata

  defp direct(mission_state, keys),
    do: Collection.direct_artifacts(Collection.stringified(mission_state), "mission_state", keys)
end
