defmodule OrbitalDynamics.CampaignPlanner.TimelineFeedbackSourceMetadata do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries

  alias OrbitalDynamics.CampaignPlanner.{
    OperationalFeedbackSourceMetadata,
    ReviewSourceReports,
    ScalarValues
  }

  def prior_plan(prior_plan, callbacks) do
    ReviewSourceReports.timeline_feedback_source_metadata(
      callback!(callbacks, :prior_plan_reports).(prior_plan),
      source_metadata_callbacks(callbacks)
    )
  end

  def mission_state(mission_state, callbacks) do
    ReviewSourceReports.timeline_feedback_source_metadata(
      callback!(callbacks, :mission_state_reports).(mission_state),
      source_metadata_callbacks(callbacks)
    )
  end

  defp source_metadata_callbacks(callbacks) do
    Keyword.get(callbacks, :source_metadata_callbacks, default_source_metadata_callbacks())
  end

  defp default_source_metadata_callbacks do
    [
      operational_feedback_provenance_trust_boundaries: &TrustBoundaries.provenance_boundaries/1,
      numeric_or_nil: &ScalarValues.numeric_or_nil/1,
      merge_feedback_trust_boundary_maps: &TrustBoundaries.merge_maps/1,
      operational_feedback_value_present: &OperationalFeedbackSourceMetadata.value_present?/1,
      put_feedback_trust_boundary: &TrustBoundaries.put_boundary/4
    ]
  end

  defp callback!(callbacks, name), do: Keyword.fetch!(callbacks, name)
end
