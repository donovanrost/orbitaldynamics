defmodule OrbitalDynamics.CampaignPlanner.CadenceImportSourceReports do
  @moduledoc false

  # Cadence import manifests (direct maps or lists of maps, and embedded in
  # result artifacts) and the review and operational feedback rows they
  # carry. Mission state result artifacts are read from the mission state as
  # given.

  alias OrbitalDynamics.CampaignPlanner.{
    CadenceImportFeedbackRows,
    OperationalFeedbackNormalization,
    OperationalFeedbackSourceMetadata
  }

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection
  alias __MODULE__.Rows

  @keys ["source_cadence_import_manifest", "cadence_import_manifest"]

  def cadence_import_manifests(mission_state) do
    direct(mission_state, @keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @keys)
  end

  def prior_plan_cadence_import_manifests(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_artifacts(prior_plan, "prior_plan", ["cadence_import_manifest"]) ++
      Collection.embedded(prior_plan, "prior_plan", @keys)
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @keys, do: {key, &direct(&1, [key])})
    )
  end

  defdelegate pressure_rows_with_source(manifests_with_sources), to: Rows

  def source_review_rows(manifests_with_sources),
    do: manifests_with_sources |> Rows.rows() |> CadenceImportFeedbackRows.source_review_rows()

  def all_operational_feedback_rows(manifests_with_sources) do
    manifests_with_sources
    |> Rows.rows()
    |> CadenceImportFeedbackRows.all_operational_feedback_rows()
  end

  def operational_feedback_rows(manifests_with_sources) do
    manifests_with_sources
    |> all_operational_feedback_rows()
    |> Enum.filter(fn row ->
      case Map.get(row, "source_operational_feedback") do
        %{} = feedback -> operational_feedback_data_keys(feedback) != []
        _feedback -> false
      end
    end)
  end

  def source_review_metadata(manifests_with_sources) do
    manifests_with_sources
    |> source_review_rows()
    |> CadenceImportFeedbackRows.source_review_metadata()
  end

  def source_operational_feedback_metadata(manifests_with_sources) do
    manifests_with_sources
    |> all_operational_feedback_rows()
    |> CadenceImportFeedbackRows.source_operational_feedback_metadata()
  end

  defp direct(mission_state, keys),
    do: Collection.direct_artifacts(Collection.stringified(mission_state), "mission_state", keys)

  defp operational_feedback_data_keys(feedback) do
    OperationalFeedbackSourceMetadata.data_keys(
      feedback,
      normalize_operational_feedback: &OperationalFeedbackNormalization.normalize/1
    )
  end
end
