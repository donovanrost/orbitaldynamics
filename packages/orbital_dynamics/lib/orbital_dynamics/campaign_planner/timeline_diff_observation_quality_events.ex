defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationQualityEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ObservationFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationQualityEventPayload
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationQualityFields

  def timeline_diff_changed_observation_quality_gap?(row) do
    score = TimelineDiffObservationQualityFields.image_quality_score(row)
    status = TimelineDiffObservationQualityFields.image_quality_status(row)

    cloud_cover_fraction =
      TimelineDiffObservationQualityFields.cloud_cover_fraction(row)

    blur_score = TimelineDiffObservationQualityFields.blur_score(row)

    {factor, _source} =
      ObservationFeedbackEvents.quality_factor(
        score,
        status,
        cloud_cover_fraction,
        blur_score
      )

    TimelineDiffObservationFeedbackEvents.target_id(row) not in [nil, ""] and
      factor < 1.0 and
      (is_number(score) or is_number(cloud_cover_fraction) or is_number(blur_score) or
         status not in [nil, ""])
  end

  def timeline_diff_changed_observation_quality_event(row, source_path) do
    TimelineDiffObservationQualityEventPayload.build(row, source_path)
  end
end
