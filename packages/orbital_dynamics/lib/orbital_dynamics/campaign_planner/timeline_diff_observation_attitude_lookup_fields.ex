defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationAttitudeLookupFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationAttitudeTelemetryFields

  def planned_attitude_target_id(row) do
    TimelineDiffFieldValues.first_string(row, [
      "planned_attitude_target_id",
      "source_attitude_target_id",
      ["source_activity_context", "attitude_target_id"],
      ["source_activity_context", "attitude_target", "id"],
      ["source_activity_context", "attitude_target", "target_id"]
    ])
  end

  def realized_attitude_target_id(row) do
    TimelineDiffFieldValues.first_string(row, [
      "realized_attitude_target_id",
      "replacement_attitude_target_id",
      ["replacement_activity_context", "attitude_target_id"],
      ["replacement_activity_context", "attitude_target", "id"],
      ["replacement_activity_context", "attitude_target", "target_id"]
    ])
  end

  def planned_attitude_mode(row) do
    status =
      TimelineDiffFieldValues.first_string(row, [
        "planned_attitude_mode",
        "source_attitude_mode",
        ["source_activity_context", "attitude_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def realized_attitude_mode(row) do
    status =
      TimelineDiffFieldValues.first_string(row, [
        "realized_attitude_mode",
        "replacement_attitude_mode",
        ["replacement_activity_context", "attitude_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def attitude_status(row) do
    TimelineDiffObservationAttitudeTelemetryFields.attitude_status(row)
  end

  def attitude_error_deg(row) do
    TimelineDiffObservationAttitudeTelemetryFields.attitude_error_deg(row)
  end

  def attitude_model(row) do
    TimelineDiffObservationAttitudeTelemetryFields.attitude_model(row)
  end

  def attitude_source(row) do
    TimelineDiffObservationAttitudeTelemetryFields.attitude_source(row)
  end
end
