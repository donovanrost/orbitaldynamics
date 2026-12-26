defmodule Orbital.Timeline.Feedback.ReconciliationFields do
  @moduledoc false

  @compared_fields [
    {"direction", "direction"},
    {"ground_station", "ground_station_id"},
    {"target", "target_id"},
    {"resource", "resource_id"},
    {"collection", "collection_id"},
    {"product", "product_id"},
    {"product_ids", "product_ids"},
    {"payload", "payload_id"},
    {"instrument", "instrument_id"},
    {"pointing_target", "pointing_target_id"},
    {"pointing_mode", "pointing_mode"},
    {"attitude_target", "attitude_target_id"},
    {"attitude_mode", "attitude_mode"},
    {"link_protocol", "link_protocol"},
    {"frequency_band", "frequency_band"},
    {"modulation", "modulation"},
    {"coding_scheme", "coding_scheme"},
    {"polarization", "polarization"},
    {"source_window", "source_window_id"}
  ]

  @mismatch_fields [
    {"direction", "direction_match_status"},
    {"ground_station", "ground_station_match_status"},
    {"target", "target_match_status"},
    {"resource", "resource_match_status"},
    {"collection", "collection_match_status"},
    {"product", "product_match_status"},
    {"product_ids", "product_ids_match_status"},
    {"payload", "payload_match_status"},
    {"instrument", "instrument_match_status"},
    {"pointing_target", "pointing_target_match_status"},
    {"link_protocol", "link_protocol_match_status"},
    {"frequency_band", "frequency_band_match_status"},
    {"modulation", "modulation_match_status"},
    {"coding_scheme", "coding_scheme_match_status"},
    {"polarization", "polarization_match_status"},
    {"source_window", "source_window_match_status"}
  ]

  # Each rule names the effective value, the two source columns and an
  # optional comparison. Compile the names once and visit only present keys.
  @station ~w(
    station_availability
    station_contention_status
    capacity_fraction
    capacity_fraction_min
    capacity_fraction_max
    station_calendar_entry_id
    station_calendar_provider_id
    station_calendar_provider_entry_id
    station_calendar_directions
    station_calendar_status
    station_calendar_overlap_count
    station_calendar_overlap_entry_ids
    station_calendar_overlap_availabilities
    station_calendar_entry_ambiguous
    station_calendar_ambiguous_entry_count
    station_calendar_ambiguous_entry_ids
    station_calendar_reservation_overlap_count
    station_calendar_reservation_ids
    station_calendar_reservation_expires_at_s
    station_calendar_reserved_by
    station_calendar_reservation_statuses
    station_calendar_trust_boundary_status
    source_station_calendar_entry
    source_station_calendar_overlaps
    station_reservation_id
    station_reservation_expires_at_s
    station_reserved_by
    station_reservation_status
    station_reservation_match_status
  )
  @prefer_realized @station ++ ~w(pointing_error_deg pointing_status pointing_model
    pointing_source pointing_confidence attitude_error_deg attitude_status attitude_model
    attitude_source attitude_confidence lighting_condition_detail lighting_condition_model
    lighting_detail_model lighting_confidence image_quality_source min_operating_temperature_c
    max_operating_temperature_c thermal_margin_c thermal_status thermal_model thermal_source
    thermal_confidence fuel_margin power_margin storage_margin downlink_margin battery_capacity_wh
    battery_energy_used_wh battery_energy_generated_wh battery_state_of_charge
    incompatible_activity_types suppressed_activity_types)
  @both ~w(bit_error_rate packet_loss_rate frame_loss_rate carrier_lock symbol_lock
    link_quality_status eclipse_overlap_fraction eclipse_overlap_s)
  @compare ~w(command_authorized command_safety_checked image_quality_status
    spacecraft_available payload_available antenna_available degraded mode)
  @compare_plan ~w(command_authority_status required_authority command_safety_status lighting_condition)
  @differences [
    {"data_rate_mbps", "data_rate_delta_mbps"},
    {"link_margin_db", "link_margin_delta_db"},
    {"snr_db", "snr_delta_db"},
    {"eb_no_db", "eb_no_delta_db"},
    {"image_quality_score", "image_quality_score_delta"},
    {"cloud_cover_fraction", "cloud_cover_fraction_delta"},
    {"blur_score", "blur_score_delta"}
  ]
  @angles ~w(off_nadir_angle slew_angle roll pitch yaw)
  @rules for(
           {identity, field} <- @compared_fields,
           do: {field, :plan, {:match, identity <> "_match_status"}}
         ) ++
           for(field <- @compare_plan, do: {field, :plan, {:match, field <> "_match_status"}}) ++
           for(field <- @compare, do: {field, :actual, {:match, field <> "_match_status"}}) ++
           for(field <- @both, do: {field, :actual, nil}) ++
           for({field, delta} <- @differences, do: {field, :actual, {:delta, delta}}) ++
           for(angle <- @angles, do: {angle <> "_deg", :none, {:delta, angle <> "_delta_deg"}})
  @fields Map.from_keys(@prefer_realized, :actual)
          |> Map.merge(Map.from_keys(~w(boresight_axis thermal_zone_id spacecraft_id), :plan))
          |> Map.merge(
            Map.new(@rules, fn {field, prefer, comparison} ->
              {field, {prefer, "planned_" <> field, "realized_" <> field, comparison}}
            end)
          )

  @planned for(field <- ~w(
    dependency_activity_ids dependency_timeline_ids exclusive_with_activity_ids
    exclusive_with_timeline_ids scheduler_handoff_status scheduler_handoff_type
    scheduler_handoff_id scheduler_handoff_contract has_scheduler_handoff
    timeline_integrity_status timeline_integrity_issue_count
    timeline_integrity_issue_types timeline_integrity_issues invalid_activity_input
    invalid_activity_input_reason missing_dependency_activity_ids
    missing_dependency_timeline_ids dependency_cycle_activity_ids
    dependency_cycle_timeline_ids dependency_order_violation_activity_ids
    dependency_order_violation_timeline_ids exclusivity_violation_activity_ids
    exclusivity_violation_timeline_ids exclusivity_violation_group
  ), into: %{}, do: {field, field})
           |> Map.merge(%{
             "required_operator_action" => "planned_operator_action",
             "operator_action_reason" => "planned_operator_action_reason",
             "superseded_required_operator_action" => "superseded_planned_operator_action",
             "superseded_operator_action_reason" => "superseded_planned_operator_action_reason"
           })
  @realized for(field <- ~w(
    realized_activity_id invalid_realized_feedback_input
    invalid_realized_feedback_input_reason invalid_realized_feedback_sections
    unsupported_realized_status invalid_scheduler_handoff invalid_scheduler_handoff_reason
    source_scheduler_handoff
  ), into: %{}, do: {field, field})
            |> Map.merge(%{
              "timeline_id" => "realized_timeline_id",
              "source" => "realized_source",
              "provider" => "realized_provider",
              "source_quality" => "realized_source_quality",
              "adapter" => "realized_adapter",
              "adapter_version" => "realized_adapter_version",
              "external_id" => "realized_external_id",
              "schema_contract" => "realized_schema_contract",
              "trust_boundary" => "realized_trust_boundary",
              "received_at" => "realized_received_at",
              "ingested_at" => "realized_ingested_at",
              "provenance" => "realized_provenance"
            })

  @planned_rules Map.merge(@fields, @planned)
  @realized_rules Map.merge(@fields, @realized)

  def append(pairs, planned, realized) do
    plan = planned || %{}
    actual = realized || %{}
    p = Map.get(plan, "planned_temperature_c")
    r = Map.get(actual, "actual_temperature_c")

    pairs =
      pairs
      |> put("source_window_type", Map.get(plan, "source_window_type"))
      |> put("planned_temperature_c", p)
      |> put("actual_temperature_c", r)
      |> put("temperature_delta_c", delta(p, r))

    pairs =
      :maps.fold(
        fn key, value, acc ->
          case @planned_rules do
            %{^key => dest} when is_binary(dest) -> put(acc, dest, value)
            %{^key => rule} -> project(acc, key, rule, value, Map.get(actual, key))
            _ -> acc
          end
        end,
        pairs,
        plan
      )

    :maps.fold(
      fn key, value, acc ->
        case @realized_rules do
          %{^key => dest} when is_binary(dest) -> put(acc, dest, value)
          %{^key => rule} when not is_map_key(plan, key) -> project(acc, key, rule, nil, value)
          _ -> acc
        end
      end,
      pairs,
      actual
    )
  end

  defp project(acc, key, {prefer, pk, rk, comparison}, p, r) do
    acc = acc |> project(key, prefer, p, r) |> put(pk, p) |> put(rk, r)

    case comparison do
      nil -> acc
      {:match, name} -> put(acc, name, match_status(p, r))
      {:delta, name} -> put(acc, name, delta(p, r))
    end
  end

  defp project(acc, key, :plan, p, r), do: put(acc, key, p || r)
  defp project(acc, key, :actual, p, r), do: put(acc, key, if(is_nil(r), do: p, else: r))
  defp project(acc, _, :none, _, _), do: acc

  defp delta(p, r) when is_number(p) and is_number(r), do: r - p
  defp delta(_, _), do: nil

  defp put(acc, _, nil), do: acc
  defp put(acc, k, v), do: [{k, v} | acc]

  def put_mismatch_summary(row) do
    mismatch_fields =
      @mismatch_fields
      |> Enum.filter(fn {_field, status_field} -> row[status_field] == "mismatch" end)
      |> Enum.map(fn {field, _status_field} -> field end)

    if mismatch_fields == [] do
      row
    else
      row
      |> Map.put("identity_mismatch_fields", mismatch_fields)
      |> Map.put("identity_mismatch_count", length(mismatch_fields))
      |> Map.put("identity_match_status", "mismatch")
    end
  end

  defp match_status(planned, realized)
       when planned in [nil, "", []] and realized in [nil, "", []],
       do: nil

  defp match_status(planned, _realized) when planned in [nil, "", []], do: "realized_only"
  defp match_status(_planned, realized) when realized in [nil, "", []], do: "planned_only"
  defp match_status(value, value), do: "matched"
  defp match_status(_planned, _realized), do: "mismatch"
end
