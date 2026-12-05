defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationAttitudeLookupFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingAssessment
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingLookupFields

  def feedback_target_id(row) do
    [
      planned_pointing_target_id(row),
      planned_attitude_target_id(row),
      row["planned_target_id"],
      row["source_target_id"],
      get_in(row, ["source_activity_context", "target_id"]),
      TimelineDiffObservationFeedbackEvents.target_id(row)
    ]
    |> Enum.find(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  def factor(row) do
    TimelineDiffObservationPointingAssessment.factor(row)
  end

  def reasons(row) do
    TimelineDiffObservationPointingAssessment.reasons(row)
  end

  def match_status(row, field) do
    TimelineDiffObservationPointingLookupFields.match_status(row, field)
  end

  def planned_pointing_target_id(row) do
    TimelineDiffObservationPointingLookupFields.planned_pointing_target_id(row)
  end

  def realized_pointing_target_id(row) do
    TimelineDiffObservationPointingLookupFields.realized_pointing_target_id(row)
  end

  def planned_attitude_target_id(row) do
    TimelineDiffObservationAttitudeLookupFields.planned_attitude_target_id(row)
  end

  def realized_attitude_target_id(row) do
    TimelineDiffObservationAttitudeLookupFields.realized_attitude_target_id(row)
  end

  def planned_pointing_mode(row) do
    TimelineDiffObservationPointingLookupFields.planned_pointing_mode(row)
  end

  def realized_pointing_mode(row) do
    TimelineDiffObservationPointingLookupFields.realized_pointing_mode(row)
  end

  def planned_attitude_mode(row) do
    TimelineDiffObservationAttitudeLookupFields.planned_attitude_mode(row)
  end

  def realized_attitude_mode(row) do
    TimelineDiffObservationAttitudeLookupFields.realized_attitude_mode(row)
  end

  def pointing_status(row) do
    TimelineDiffObservationPointingLookupFields.pointing_status(row)
  end

  def attitude_status(row) do
    TimelineDiffObservationAttitudeLookupFields.attitude_status(row)
  end

  def pointing_error_deg(row) do
    TimelineDiffObservationPointingLookupFields.pointing_error_deg(row)
  end

  def attitude_error_deg(row) do
    TimelineDiffObservationAttitudeLookupFields.attitude_error_deg(row)
  end

  def pointing_model(row) do
    TimelineDiffObservationPointingLookupFields.pointing_model(row)
  end

  def pointing_source(row) do
    TimelineDiffObservationPointingLookupFields.pointing_source(row)
  end

  def attitude_model(row) do
    TimelineDiffObservationAttitudeLookupFields.attitude_model(row)
  end

  def attitude_source(row) do
    TimelineDiffObservationAttitudeLookupFields.attitude_source(row)
  end
end
