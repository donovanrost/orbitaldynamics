defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffDownlinkFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityTelemetryFields
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields

  alias OrbitalDynamics.CampaignPlanner.{
    TimelineDiffActivityFields,
    TimelineDiffContactFeedbackEvents,
    TimelineDiffDownlinkFeedbackEvents,
    TimelineDiffFieldValues,
    TimelineDiffLinkQualityFields,
    TimelineDiffLinkQualityTelemetryFields,
    TimelineDiffStatusTransitionFields,
    ValueEncoding
  }

  def timeline_diff_changed_link_quality_pressure_row?(row) do
    row["diff_status"] == "changed" and
      (TimelineDiffDownlinkFeedbackEvents.downlink?(row) or
         TimelineDiffContactFeedbackEvents.contact?(row)) and
      timeline_diff_changed_link_quality_gap?(row) and
      not TimelineDiffContactFeedbackEvents.gap?(row)
  end

  def timeline_diff_changed_link_quality_events(row, source_path) do
    if timeline_diff_changed_link_quality_gap?(row) and
         not TimelineDiffContactFeedbackEvents.gap?(row) do
      [timeline_diff_changed_link_quality_event(row, source_path)]
    else
      []
    end
  end

  def timeline_diff_changed_link_quality_gap?(row) do
    TimelineDiffLinkQualityFields.link_quality_gap?(row)
  end

  defp timeline_diff_changed_link_quality_event(row, source_path) do
    %{
      "type" => "contact_success_feedback",
      "scenario_id" => TimelineDiffActivityFields.scenario_id(row),
      "ground_station_id" => TimelineDiffActivityFields.ground_station_id(row),
      "starts_at_s" => TimelineDiffActivityFields.window_start_s(row),
      "ends_at_s" => TimelineDiffActivityFields.window_end_s(row),
      "contact_success_factor" => 0.0,
      "contact_result" => TimelineDiffContactFeedbackEvents.result(row),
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
      "link_profile_mismatch_fields" =>
        TimelineDiffLinkQualityFields.link_profile_mismatch_fields(row),
      "link_protocol" => TimelineDiffLinkQualityFields.link_profile_value(row, "link_protocol"),
      "planned_link_protocol" =>
        TimelineDiffLinkQualityFields.planned_link_profile_value(row, "link_protocol"),
      "realized_link_protocol" =>
        TimelineDiffLinkQualityFields.realized_link_profile_value(row, "link_protocol"),
      "link_protocol_match_status" =>
        TimelineDiffLinkQualityFields.link_profile_match_status(row, "link_protocol"),
      "frequency_band" => TimelineDiffLinkQualityFields.link_profile_value(row, "frequency_band"),
      "planned_frequency_band" =>
        TimelineDiffLinkQualityFields.planned_link_profile_value(row, "frequency_band"),
      "realized_frequency_band" =>
        TimelineDiffLinkQualityFields.realized_link_profile_value(
          row,
          "frequency_band"
        ),
      "frequency_band_match_status" =>
        TimelineDiffLinkQualityFields.link_profile_match_status(row, "frequency_band"),
      "modulation" => TimelineDiffLinkQualityFields.link_profile_value(row, "modulation"),
      "planned_modulation" =>
        TimelineDiffLinkQualityFields.planned_link_profile_value(row, "modulation"),
      "realized_modulation" =>
        TimelineDiffLinkQualityFields.realized_link_profile_value(row, "modulation"),
      "modulation_match_status" =>
        TimelineDiffLinkQualityFields.link_profile_match_status(row, "modulation"),
      "coding_scheme" => TimelineDiffLinkQualityFields.link_profile_value(row, "coding_scheme"),
      "planned_coding_scheme" =>
        TimelineDiffLinkQualityFields.planned_link_profile_value(row, "coding_scheme"),
      "realized_coding_scheme" =>
        TimelineDiffLinkQualityFields.realized_link_profile_value(row, "coding_scheme"),
      "coding_scheme_match_status" =>
        TimelineDiffLinkQualityFields.link_profile_match_status(row, "coding_scheme"),
      "polarization" => TimelineDiffLinkQualityFields.link_profile_value(row, "polarization"),
      "planned_polarization" =>
        TimelineDiffLinkQualityFields.planned_link_profile_value(row, "polarization"),
      "realized_polarization" =>
        TimelineDiffLinkQualityFields.realized_link_profile_value(row, "polarization"),
      "polarization_match_status" =>
        TimelineDiffLinkQualityFields.link_profile_match_status(row, "polarization"),
      "data_rate_mbps" => TimelineDiffLinkQualityFields.link_profile_data_rate_mbps(row),
      "planned_data_rate_mbps" => TimelineDiffLinkQualityFields.planned_data_rate_mbps(row),
      "realized_data_rate_mbps" => TimelineDiffLinkQualityFields.realized_data_rate_mbps(row),
      "data_rate_delta_mbps" => TimelineDiffLinkQualityFields.data_rate_delta_mbps(row),
      "data_rate_match_status" => TimelineDiffLinkQualityFields.data_rate_match_status(row),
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
      "derivation_reasons" => TimelineDiffLinkQualityFields.link_quality_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffActivityFields.ground_station_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
