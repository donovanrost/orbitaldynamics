defmodule Orbital.ReplanningEvidence.TimelineDiffContact.LinkQuality do
  @moduledoc """
  Link-quality fields, assessment and pressure events for timeline-diff rows.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.ScalarValues

  alias Orbital.ReplanningEvidence.TimelineDiffContact.FeedbackEvents,
    as: TimelineDiffContactFeedbackEvents

  alias Orbital.ReplanningEvidence.TimelineDiffDownlinkFeedbackEvents
  alias Orbital.ReplanningEvidence.TimelineDiffFields

  defp link_profile_value(row, field) do
    realized_link_profile_value(row, field) ||
      planned_link_profile_value(row, field)
  end

  defp planned_link_profile_value(row, field) do
    TimelineDiffFields.first_string(row, [
      "planned_#{field}",
      "source_planned_#{field}",
      "source_#{field}",
      ["source_activity_context", "planned_#{field}"],
      ["source_activity_context", field],
      ["source_activity_context", "link", field],
      ["source_activity_context", "communications", field],
      ["source_activity_context", "throughput_model", field]
    ])
  end

  defp realized_link_profile_value(row, field) do
    TimelineDiffFields.first_string(row, [
      "realized_#{field}",
      "replacement_realized_#{field}",
      "replacement_#{field}",
      ["replacement_activity_context", "realized_#{field}"],
      ["replacement_activity_context", field],
      ["replacement_activity_context", "link", field],
      ["replacement_activity_context", "communications", field],
      ["replacement_activity_context", "throughput_model", field]
    ])
  end

  defp link_profile_match_status(row, field) do
    TimelineDiffFields.match_status(
      planned_link_profile_value(row, field),
      realized_link_profile_value(row, field)
    )
  end

  def link_quality_gap?(row) do
    link_quality_failure?(row) or link_profile_mismatch?(row)
  end

  defp link_quality_reasons(row) do
    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_link_quality")
    |> maybe_append_reason(
      carrier_lock(row) == false,
      "carrier_lock_lost"
    )
    |> maybe_append_reason(
      symbol_lock(row) == false,
      "symbol_lock_lost"
    )
    |> maybe_append_reason(
      negative_link_margin?(link_margin_db(row)),
      "negative_link_margin"
    )
    |> maybe_append_reason(
      link_quality_failure_status?(link_quality_status(row)),
      "link_quality_status_#{link_quality_status(row)}"
    )
    |> maybe_append_reason(link_profile_mismatch?(row), "link_profile_mismatch")
    |> Kernel.++(Enum.map(link_profile_mismatch_fields(row), &"#{&1}_mismatch"))
    |> Enum.reverse()
  end

  defp link_profile_mismatch_fields(row) do
    string_mismatches =
      ["link_protocol", "frequency_band", "modulation", "coding_scheme", "polarization"]
      |> Enum.filter(
        &(link_profile_match_status(row, &1) ==
            "mismatch")
      )

    if data_rate_match_status(row) == "mismatch" do
      string_mismatches ++ ["data_rate"]
    else
      string_mismatches
    end
  end

  defp link_quality_failure?(row) do
    carrier_lock(row) == false or
      symbol_lock(row) == false or
      negative_link_margin?(link_margin_db(row)) or
      link_quality_failure_status?(link_quality_status(row))
  end

  defp link_profile_mismatch?(row) do
    link_profile_mismatch_fields(row) != []
  end

  defp link_quality_failure_status?(status) when is_binary(status) do
    status in [
      "below_threshold",
      "degraded",
      "failed",
      "failure",
      "link_failed",
      "lock_lost",
      "low_margin",
      "lost_lock",
      "no_lock",
      "poor",
      "unusable"
    ]
  end

  defp link_quality_failure_status?(_status), do: false

  defp negative_link_margin?(value), do: is_number(value) and value < 0.0

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, false, _reason), do: reasons

  defp link_profile_data_rate_mbps(row) do
    realized_data_rate_mbps(row) || planned_data_rate_mbps(row)
  end

  defp data_rate_delta_mbps(row) do
    planned = planned_data_rate_mbps(row)
    realized = realized_data_rate_mbps(row)

    if is_number(planned) and is_number(realized), do: realized - planned
  end

  defp data_rate_match_status(row) do
    planned = planned_data_rate_mbps(row)
    realized = realized_data_rate_mbps(row)

    cond do
      not is_number(planned) and not is_number(realized) -> nil
      not is_number(planned) -> "realized_only"
      not is_number(realized) -> "planned_only"
      abs(realized - planned) <= 1.0e-9 -> "matched"
      true -> "mismatch"
    end
  end

  defp planned_data_rate_mbps(row) do
    first_data_rate_mbps(row,
      mbps_fields: [
        "planned_data_rate_mbps",
        "planned_downlink_rate_mbps",
        "source_planned_data_rate_mbps",
        "source_data_rate_mbps",
        "source_downlink_rate_mbps",
        ["source_activity_context", "planned_data_rate_mbps"],
        ["source_activity_context", "data_rate_mbps"],
        ["source_activity_context", "downlink_rate_mbps"],
        ["source_activity_context", "link", "data_rate_mbps"],
        ["source_activity_context", "communications", "data_rate_mbps"],
        ["source_activity_context", "throughput_model", "data_rate_mbps"]
      ],
      mb_s_fields: [
        "planned_data_rate_mb_s",
        "planned_downlink_rate_mb_s",
        "source_planned_data_rate_mb_s",
        "source_data_rate_mb_s",
        "source_downlink_rate_mb_s",
        ["source_activity_context", "planned_data_rate_mb_s"],
        ["source_activity_context", "data_rate_mb_s"],
        ["source_activity_context", "downlink_rate_mb_s"],
        ["source_activity_context", "link", "data_rate_mb_s"],
        ["source_activity_context", "communications", "data_rate_mb_s"],
        ["source_activity_context", "throughput_model", "data_rate_mb_s"]
      ]
    )
  end

  defp realized_data_rate_mbps(row) do
    first_data_rate_mbps(row,
      mbps_fields: [
        "realized_data_rate_mbps",
        "actual_data_rate_mbps",
        "realized_downlink_rate_mbps",
        "actual_downlink_rate_mbps",
        "replacement_realized_data_rate_mbps",
        "replacement_actual_data_rate_mbps",
        "replacement_data_rate_mbps",
        "replacement_downlink_rate_mbps",
        ["replacement_activity_context", "realized_data_rate_mbps"],
        ["replacement_activity_context", "actual_data_rate_mbps"],
        ["replacement_activity_context", "data_rate_mbps"],
        ["replacement_activity_context", "downlink_rate_mbps"],
        ["replacement_activity_context", "link", "data_rate_mbps"],
        ["replacement_activity_context", "communications", "data_rate_mbps"],
        ["replacement_activity_context", "throughput_model", "data_rate_mbps"],
        ["replacement_activity_context", "throughput_model", "actual_data_rate_mbps"]
      ],
      mb_s_fields: [
        "realized_data_rate_mb_s",
        "actual_data_rate_mb_s",
        "realized_downlink_rate_mb_s",
        "actual_downlink_rate_mb_s",
        "replacement_realized_data_rate_mb_s",
        "replacement_actual_data_rate_mb_s",
        "replacement_data_rate_mb_s",
        "replacement_downlink_rate_mb_s",
        ["replacement_activity_context", "realized_data_rate_mb_s"],
        ["replacement_activity_context", "actual_data_rate_mb_s"],
        ["replacement_activity_context", "data_rate_mb_s"],
        ["replacement_activity_context", "downlink_rate_mb_s"],
        ["replacement_activity_context", "link", "data_rate_mb_s"],
        ["replacement_activity_context", "communications", "data_rate_mb_s"],
        ["replacement_activity_context", "throughput_model", "data_rate_mb_s"],
        ["replacement_activity_context", "throughput_model", "actual_data_rate_mb_s"]
      ]
    )
  end

  defp first_data_rate_mbps(row, opts) do
    case TimelineDiffFields.first_number(
           row,
           Keyword.fetch!(opts, :mbps_fields)
         ) do
      value when is_number(value) ->
        value

      _value ->
        row
        |> TimelineDiffFields.first_number(Keyword.fetch!(opts, :mb_s_fields))
        |> case do
          value when is_number(value) -> value * 8.0
          _value -> nil
        end
    end
  end

  def carrier_lock(row) do
    TimelineDiffFields.first_boolean(row, [
      "realized_carrier_lock",
      "replacement_realized_carrier_lock",
      ["replacement_activity_context", "realized_carrier_lock"],
      ["replacement_activity_context", "carrier_lock"],
      ["replacement_activity_context", "link", "carrier_lock"],
      ["replacement_activity_context", "communications", "carrier_lock"],
      "carrier_lock",
      "replacement_carrier_lock",
      "source_realized_carrier_lock",
      ["source_activity_context", "realized_carrier_lock"],
      ["source_activity_context", "carrier_lock"],
      ["source_activity_context", "link", "carrier_lock"],
      ["source_activity_context", "communications", "carrier_lock"]
    ])
  end

  def symbol_lock(row) do
    TimelineDiffFields.first_boolean(row, [
      "realized_symbol_lock",
      "replacement_realized_symbol_lock",
      ["replacement_activity_context", "realized_symbol_lock"],
      ["replacement_activity_context", "symbol_lock"],
      ["replacement_activity_context", "link", "symbol_lock"],
      ["replacement_activity_context", "communications", "symbol_lock"],
      "symbol_lock",
      "replacement_symbol_lock",
      "source_realized_symbol_lock",
      ["source_activity_context", "realized_symbol_lock"],
      ["source_activity_context", "symbol_lock"],
      ["source_activity_context", "link", "symbol_lock"],
      ["source_activity_context", "communications", "symbol_lock"]
    ])
  end

  def link_margin_db(row) do
    TimelineDiffFields.first_number(row, [
      "realized_link_margin_db",
      "replacement_realized_link_margin_db",
      ["replacement_activity_context", "realized_link_margin_db"],
      ["replacement_activity_context", "link_margin_db"],
      ["replacement_activity_context", "link", "link_margin_db"],
      ["replacement_activity_context", "communications", "link_margin_db"],
      "link_margin_db",
      "replacement_link_margin_db",
      "source_realized_link_margin_db",
      ["source_activity_context", "realized_link_margin_db"],
      ["source_activity_context", "link_margin_db"],
      ["source_activity_context", "link", "link_margin_db"],
      ["source_activity_context", "communications", "link_margin_db"]
    ])
  end

  def snr_db(row) do
    TimelineDiffFields.first_number(row, [
      "realized_snr_db",
      "replacement_realized_snr_db",
      ["replacement_activity_context", "realized_snr_db"],
      ["replacement_activity_context", "snr_db"],
      ["replacement_activity_context", "link", "snr_db"],
      ["replacement_activity_context", "communications", "snr_db"],
      "snr_db",
      "replacement_snr_db",
      "source_realized_snr_db",
      ["source_activity_context", "realized_snr_db"],
      ["source_activity_context", "snr_db"],
      ["source_activity_context", "link", "snr_db"],
      ["source_activity_context", "communications", "snr_db"]
    ])
  end

  def eb_no_db(row) do
    TimelineDiffFields.first_number(row, [
      "realized_eb_no_db",
      "replacement_realized_eb_no_db",
      ["replacement_activity_context", "realized_eb_no_db"],
      ["replacement_activity_context", "eb_no_db"],
      ["replacement_activity_context", "link", "eb_no_db"],
      ["replacement_activity_context", "communications", "eb_no_db"],
      "eb_no_db",
      "replacement_eb_no_db",
      "source_realized_eb_no_db",
      ["source_activity_context", "realized_eb_no_db"],
      ["source_activity_context", "eb_no_db"],
      ["source_activity_context", "link", "eb_no_db"],
      ["source_activity_context", "communications", "eb_no_db"]
    ])
  end

  def bit_error_rate(row) do
    TimelineDiffFields.first_number(row, [
      "realized_bit_error_rate",
      "replacement_realized_bit_error_rate",
      ["replacement_activity_context", "realized_bit_error_rate"],
      ["replacement_activity_context", "bit_error_rate"],
      ["replacement_activity_context", "link", "bit_error_rate"],
      ["replacement_activity_context", "communications", "bit_error_rate"],
      "bit_error_rate",
      "replacement_bit_error_rate",
      "source_realized_bit_error_rate",
      ["source_activity_context", "realized_bit_error_rate"],
      ["source_activity_context", "bit_error_rate"],
      ["source_activity_context", "link", "bit_error_rate"],
      ["source_activity_context", "communications", "bit_error_rate"]
    ])
  end

  def packet_loss_rate(row) do
    TimelineDiffFields.first_number(row, [
      "realized_packet_loss_rate",
      "replacement_realized_packet_loss_rate",
      ["replacement_activity_context", "realized_packet_loss_rate"],
      ["replacement_activity_context", "packet_loss_rate"],
      ["replacement_activity_context", "link", "packet_loss_rate"],
      ["replacement_activity_context", "communications", "packet_loss_rate"],
      "packet_loss_rate",
      "replacement_packet_loss_rate",
      "source_realized_packet_loss_rate",
      ["source_activity_context", "realized_packet_loss_rate"],
      ["source_activity_context", "packet_loss_rate"],
      ["source_activity_context", "link", "packet_loss_rate"],
      ["source_activity_context", "communications", "packet_loss_rate"]
    ])
  end

  def frame_loss_rate(row) do
    TimelineDiffFields.first_number(row, [
      "realized_frame_loss_rate",
      "replacement_realized_frame_loss_rate",
      ["replacement_activity_context", "realized_frame_loss_rate"],
      ["replacement_activity_context", "frame_loss_rate"],
      ["replacement_activity_context", "link", "frame_loss_rate"],
      ["replacement_activity_context", "communications", "frame_loss_rate"],
      "frame_loss_rate",
      "replacement_frame_loss_rate",
      "source_realized_frame_loss_rate",
      ["source_activity_context", "realized_frame_loss_rate"],
      ["source_activity_context", "frame_loss_rate"],
      ["source_activity_context", "link", "frame_loss_rate"],
      ["source_activity_context", "communications", "frame_loss_rate"]
    ])
  end

  def link_quality_status(row) do
    TimelineDiffFields.first_string(row, [
      "realized_link_quality_status",
      "replacement_realized_link_quality_status",
      ["replacement_activity_context", "realized_link_quality_status"],
      ["replacement_activity_context", "link_quality_status"],
      ["replacement_activity_context", "link", "link_quality_status"],
      ["replacement_activity_context", "communications", "link_quality_status"],
      "link_quality_status",
      "replacement_link_quality_status",
      "source_realized_link_quality_status",
      ["source_activity_context", "realized_link_quality_status"],
      ["source_activity_context", "link_quality_status"],
      ["source_activity_context", "link", "link_quality_status"],
      ["source_activity_context", "communications", "link_quality_status"]
    ])
    |> ScalarValues.normalized_status_token()
  end

  def timeline_diff_changed_link_quality_pressure_row?(row) do
    row["diff_status"] == "changed" and
      (TimelineDiffDownlinkFeedbackEvents.downlink?(row) or
         TimelineDiffContactFeedbackEvents.contact?(row)) and
      link_quality_gap?(row) and
      not TimelineDiffContactFeedbackEvents.gap?(row)
  end

  def timeline_diff_changed_link_quality_events(row, source_path) do
    if link_quality_gap?(row) and
         not TimelineDiffContactFeedbackEvents.gap?(row) do
      [timeline_diff_changed_link_quality_event(row, source_path)]
    else
      []
    end
  end

  defp timeline_diff_changed_link_quality_event(row, source_path) do
    %{
      "type" => "contact_success_feedback",
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "ground_station_id" => TimelineDiffFields.ground_station_id(row),
      "starts_at_s" => TimelineDiffFields.window_start_s(row),
      "ends_at_s" => TimelineDiffFields.window_end_s(row),
      "contact_success_factor" => 0.0,
      "contact_result" => TimelineDiffContactFeedbackEvents.result(row),
      "realized_status" => TimelineDiffFields.realized_status(row),
      "link_margin_db" => link_margin_db(row),
      "snr_db" => snr_db(row),
      "eb_no_db" => eb_no_db(row),
      "bit_error_rate" => bit_error_rate(row),
      "packet_loss_rate" => packet_loss_rate(row),
      "frame_loss_rate" => frame_loss_rate(row),
      "carrier_lock" => carrier_lock(row),
      "symbol_lock" => symbol_lock(row),
      "link_quality_status" => link_quality_status(row),
      "link_profile_mismatch_fields" => link_profile_mismatch_fields(row),
      "link_protocol" => link_profile_value(row, "link_protocol"),
      "planned_link_protocol" => planned_link_profile_value(row, "link_protocol"),
      "realized_link_protocol" => realized_link_profile_value(row, "link_protocol"),
      "link_protocol_match_status" => link_profile_match_status(row, "link_protocol"),
      "frequency_band" => link_profile_value(row, "frequency_band"),
      "planned_frequency_band" => planned_link_profile_value(row, "frequency_band"),
      "realized_frequency_band" =>
        realized_link_profile_value(
          row,
          "frequency_band"
        ),
      "frequency_band_match_status" => link_profile_match_status(row, "frequency_band"),
      "modulation" => link_profile_value(row, "modulation"),
      "planned_modulation" => planned_link_profile_value(row, "modulation"),
      "realized_modulation" => realized_link_profile_value(row, "modulation"),
      "modulation_match_status" => link_profile_match_status(row, "modulation"),
      "coding_scheme" => link_profile_value(row, "coding_scheme"),
      "planned_coding_scheme" => planned_link_profile_value(row, "coding_scheme"),
      "realized_coding_scheme" => realized_link_profile_value(row, "coding_scheme"),
      "coding_scheme_match_status" => link_profile_match_status(row, "coding_scheme"),
      "polarization" => link_profile_value(row, "polarization"),
      "planned_polarization" => planned_link_profile_value(row, "polarization"),
      "realized_polarization" => realized_link_profile_value(row, "polarization"),
      "polarization_match_status" => link_profile_match_status(row, "polarization"),
      "data_rate_mbps" => link_profile_data_rate_mbps(row),
      "planned_data_rate_mbps" => planned_data_rate_mbps(row),
      "realized_data_rate_mbps" => realized_data_rate_mbps(row),
      "data_rate_delta_mbps" => data_rate_delta_mbps(row),
      "data_rate_match_status" => data_rate_match_status(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => link_quality_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => TimelineDiffFields.ground_station_id(row),
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
