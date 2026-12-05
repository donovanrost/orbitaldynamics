defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingLookupFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationPointingTelemetryFields

  def match_status(row, field) do
    status =
      TimelineDiffFieldValues.first_string(row, [
        field,
        "replacement_#{field}",
        ["replacement_activity_context", field],
        "source_#{field}",
        ["source_activity_context", field]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def planned_pointing_target_id(row) do
    TimelineDiffFieldValues.first_string(row, [
      "planned_pointing_target_id",
      "source_pointing_target_id",
      ["source_activity_context", "pointing_target_id"],
      ["source_activity_context", "pointing_target", "id"],
      ["source_activity_context", "pointing_target", "target_id"]
    ])
  end

  def realized_pointing_target_id(row) do
    TimelineDiffFieldValues.first_string(row, [
      "realized_pointing_target_id",
      "replacement_pointing_target_id",
      ["replacement_activity_context", "pointing_target_id"],
      ["replacement_activity_context", "pointing_target", "id"],
      ["replacement_activity_context", "pointing_target", "target_id"]
    ])
  end

  def planned_pointing_mode(row) do
    status =
      TimelineDiffFieldValues.first_string(row, [
        "planned_pointing_mode",
        "source_pointing_mode",
        ["source_activity_context", "pointing_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def realized_pointing_mode(row) do
    status =
      TimelineDiffFieldValues.first_string(row, [
        "realized_pointing_mode",
        "replacement_pointing_mode",
        ["replacement_activity_context", "pointing_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def pointing_status(row) do
    TimelineDiffObservationPointingTelemetryFields.pointing_status(row)
  end

  def pointing_error_deg(row) do
    TimelineDiffObservationPointingTelemetryFields.pointing_error_deg(row)
  end

  def pointing_model(row) do
    TimelineDiffObservationPointingTelemetryFields.pointing_model(row)
  end

  def pointing_source(row) do
    TimelineDiffObservationPointingTelemetryFields.pointing_source(row)
  end
end
