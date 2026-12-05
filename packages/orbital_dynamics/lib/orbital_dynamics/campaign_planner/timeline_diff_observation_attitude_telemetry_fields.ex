defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationAttitudeTelemetryFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues

  def attitude_status(row) do
    status =
      TimelineDiffFieldValues.first_string(row, [
        "realized_attitude_status",
        "replacement_realized_attitude_status",
        ["replacement_activity_context", "realized_attitude_status"],
        ["replacement_activity_context", "attitude_status"],
        "attitude_status",
        "replacement_attitude_status",
        "source_realized_attitude_status",
        ["source_activity_context", "realized_attitude_status"],
        ["source_activity_context", "attitude_status"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def attitude_error_deg(row) do
    TimelineDiffFieldValues.first_number(row, [
      "realized_attitude_error_deg",
      "replacement_realized_attitude_error_deg",
      ["replacement_activity_context", "realized_attitude_error_deg"],
      ["replacement_activity_context", "attitude_error_deg"],
      "attitude_error_deg",
      "replacement_attitude_error_deg",
      "source_realized_attitude_error_deg",
      ["source_activity_context", "realized_attitude_error_deg"],
      ["source_activity_context", "attitude_error_deg"]
    ])
  end

  def attitude_model(row) do
    TimelineDiffFieldValues.first_string(row, [
      "attitude_model",
      "realized_attitude_model",
      "replacement_attitude_model",
      ["replacement_activity_context", "attitude_model"],
      "source_attitude_model",
      ["source_activity_context", "attitude_model"]
    ])
  end

  def attitude_source(row) do
    TimelineDiffFieldValues.first_string(row, [
      "attitude_source",
      "realized_attitude_source",
      "replacement_attitude_source",
      ["replacement_activity_context", "attitude_source"],
      "source_attitude_source",
      ["source_activity_context", "attitude_source"]
    ])
  end
end
