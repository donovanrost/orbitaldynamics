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

  alias OrbitalDynamics.CampaignPlanner.SourceEntries
  alias __MODULE__.Rows

  def cadence_import_manifests(mission_state),
    do: SourceEntries.mission_state(:cadence_import_manifest, mission_state)

  def prior_plan_cadence_import_manifests(prior_plan),
    do: SourceEntries.prior_plan(:cadence_import_manifest, prior_plan)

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

  defp operational_feedback_data_keys(feedback) do
    OperationalFeedbackSourceMetadata.data_keys(
      feedback,
      normalize_operational_feedback: &OperationalFeedbackNormalization.normalize/1
    )
  end
end
