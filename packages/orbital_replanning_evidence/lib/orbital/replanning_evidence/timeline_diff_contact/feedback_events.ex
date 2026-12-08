defmodule Orbital.ReplanningEvidence.TimelineDiffContact.FeedbackEvents do
  @moduledoc false

  alias Orbital.ReplanningEvidence.PressureSupport

  alias Orbital.ReplanningEvidence.FeedbackNumericValues
  alias Orbital.CampaignEvidence.ProviderResultValues
  alias Orbital.ReplanningEvidence.RealizedActivitySuccessValues
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.TimelineDiffFields
  alias Orbital.ReplanningEvidence.TimelineDiffContact.LinkQuality, as: TimelineDiffLinkQuality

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
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "ground_station_id" => TimelineDiffFields.ground_station_id(row),
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "contact_success_factor" => success_factor(row),
      "contact_result" => result(row),
      "realized_status" => TimelineDiffFields.realized_status(row),
      "link_margin_db" => TimelineDiffLinkQuality.link_margin_db(row),
      "snr_db" => TimelineDiffLinkQuality.snr_db(row),
      "eb_no_db" => TimelineDiffLinkQuality.eb_no_db(row),
      "bit_error_rate" => TimelineDiffLinkQuality.bit_error_rate(row),
      "packet_loss_rate" => TimelineDiffLinkQuality.packet_loss_rate(row),
      "frame_loss_rate" => TimelineDiffLinkQuality.frame_loss_rate(row),
      "carrier_lock" => TimelineDiffLinkQuality.carrier_lock(row),
      "symbol_lock" => TimelineDiffLinkQuality.symbol_lock(row),
      "link_quality_status" => TimelineDiffLinkQuality.link_quality_status(row)
    }
    |> Map.merge(TimelineDiffFields.changed_event_context(row))
    |> Map.merge(
      PressureSupport.review_feedback_tail(row, source_path, "timeline_diff",
        reasons: [
          "timeline_diff_changed_activity",
          "timeline_diff_changed_contact"
        ],
        key: TimelineDiffFields.ground_station_id(row)
      )
    )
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
        |> TimelineDiffFields.replacement_evidence()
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
