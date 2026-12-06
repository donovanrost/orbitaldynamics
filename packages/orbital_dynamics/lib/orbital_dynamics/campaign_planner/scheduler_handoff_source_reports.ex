defmodule OrbitalDynamics.CampaignPlanner.SchedulerHandoffSourceReports do
  @moduledoc false

  # scheduler handoff manifests (direct maps or lists of maps, and embedded in
  # result artifacts) and the review and operational feedback rows they
  # carry. Mission state result artifacts are read from the mission state as
  # given.

  alias OrbitalDynamics.CampaignPlanner.{
    SchedulerHandoffFeedbackRows,
    OperationalFeedbackSourceMetadata
  }

  alias OrbitalDynamics.CampaignPlanner.SourceEntries
  alias __MODULE__.Rows

  def scheduler_handoff_manifests(mission_state),
    do: SourceEntries.mission_state(:scheduler_handoff_manifest, mission_state)

  def prior_plan_scheduler_handoff_manifests(prior_plan),
    do: SourceEntries.prior_plan(:scheduler_handoff_manifest, prior_plan)

  defdelegate pressure_rows_with_source(manifests_with_sources), to: Rows

  def source_review_rows(manifests_with_sources),
    do: manifests_with_sources |> Rows.rows() |> SchedulerHandoffFeedbackRows.source_review_rows()

  def all_operational_feedback_rows(manifests_with_sources) do
    manifests_with_sources
    |> Rows.rows()
    |> SchedulerHandoffFeedbackRows.all_operational_feedback_rows()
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
    |> SchedulerHandoffFeedbackRows.source_review_metadata()
  end

  def source_operational_feedback_metadata(manifests_with_sources) do
    manifests_with_sources
    |> all_operational_feedback_rows()
    |> SchedulerHandoffFeedbackRows.source_operational_feedback_metadata()
  end

  defp operational_feedback_data_keys(feedback) do
    OperationalFeedbackSourceMetadata.data_keys(feedback)
  end
end
