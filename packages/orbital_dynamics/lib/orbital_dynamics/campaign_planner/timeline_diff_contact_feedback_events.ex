defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues
  alias OrbitalDynamics.CampaignPlanner.ProviderResultValues
  alias OrbitalDynamics.CampaignPlanner.RealizedActivitySuccessValues
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityTelemetryFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.{
    FeedbackNumericValues,
    ProviderResultValues,
    RealizedActivitySuccessValues,
    ScalarValues,
    TimelineDiffActivityFields,
    TimelineDiffLinkQualityTelemetryFields,
    TimelineDiffStatusTransitionFields
  }

  def pressure_row?(row) do
    row["diff_status"] == "changed" and contact?(row) and gap?(row)
  end

  def contact?(row) do
    type =
      row["replacement_activity_type"] || row["source_activity_type"] ||
        get_in(row, ["replacement_activity_context", "activity_type"]) ||
        get_in(row, ["replacement_activity_context", "type"]) ||
        get_in(row, ["source_activity_context", "activity_type"]) ||
        get_in(row, ["source_activity_context", "type"])

    direction =
      row["replacement_direction"] || row["source_direction"] ||
        get_in(row, ["replacement_activity_context", "direction"]) ||
        get_in(row, ["source_activity_context", "direction"])

    type in ["downlink", "tracking"] or
      (type in ["planned_contact", "contact"] and
         direction not in ["command", "uplink", "health_check"])
  end

  def gap?(row) do
    case success_factor(row) do
      value when is_number(value) -> value < 1.0
      _value -> false
    end
  end

  def event(row, source_path) do
    %{
      "type" => "contact_success_feedback",
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "ground_station_id" => TimelineDiffActivityFields.ground_station_id(row),
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "contact_success_factor" => success_factor(row),
      "contact_result" => result(row),
      "realized_status" => TimelineDiffStatusTransitionFields.realized_status(row),
      "link_margin_db" => TimelineDiffLinkQualityTelemetryFields.link_margin_db(row),
      "snr_db" => TimelineDiffLinkQualityTelemetryFields.snr_db(row),
      "eb_no_db" => TimelineDiffLinkQualityTelemetryFields.eb_no_db(row),
      "bit_error_rate" => TimelineDiffLinkQualityTelemetryFields.bit_error_rate(row),
      "packet_loss_rate" => TimelineDiffLinkQualityTelemetryFields.packet_loss_rate(row),
      "frame_loss_rate" => TimelineDiffLinkQualityTelemetryFields.frame_loss_rate(row),
      "carrier_lock" => TimelineDiffLinkQualityTelemetryFields.carrier_lock(row),
      "symbol_lock" => TimelineDiffLinkQualityTelemetryFields.symbol_lock(row),
      "link_quality_status" => TimelineDiffLinkQualityTelemetryFields.link_quality_status(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffStatusTransitionFields.status_transition(row),
      "transition_type" =>
        TimelineDiffStatusTransitionFields.transition_field(row, "transition_type"),
      "transition_category" =>
        TimelineDiffStatusTransitionFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffStatusTransitionFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffStatusTransitionFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_contact"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffActivityFields.ground_station_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  def success_factor(row) do
    [
      row["contact_success_factor"],
      row["replacement_contact_success_factor"],
      get_in(row, ["replacement_activity_context", "contact_success_factor"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        FeedbackNumericValues.clamp_unit_interval(value)

      _value ->
        row
        |> TimelineDiffActivityFields.replacement_evidence()
        |> RealizedActivitySuccessValues.contact()
    end
  end

  def result(row) do
    [
      row["replacement_contact_result"],
      get_in(row, ["replacement_activity_context", "contact_result"]),
      row["contact_result"],
      row["source_contact_result"],
      get_in(row, ["source_activity_context", "contact_result"])
    ]
    |> Enum.map(&ProviderResultValues.artifact_value(&1))
    |> Enum.find(&ProviderResultValues.artifact_string?(&1))
  end
end
