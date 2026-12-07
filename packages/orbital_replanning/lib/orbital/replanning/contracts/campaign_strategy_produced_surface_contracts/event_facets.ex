defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.EventFacets do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for the per-facet field validators of the branch comparison event summary (capacity pack, downlink, execution uncertainty, operational readiness, station reservations, timeline lifecycle and publication).
  """

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support

  @branch_comparison_operational_event_fields [
    {"branch_feedback_sources", ["feedback_source"]},
    {"branch_feedback_scopes", ["feedback_scope"]},
    {"branch_contact_results", ["contact_result"]},
    {"branch_contact_allocation_statuses", ["allocation_status"]},
    {"branch_contact_allocation_effective_statuses", ["effective_allocation_status"]},
    {"branch_contact_allocation_reasons", ["allocation_reason"]},
    {"branch_contact_allocation_review_statuses", ["review_status"]},
    {"branch_contact_allocation_approval_statuses", ["approval_status"]},
    {"branch_contact_allocation_policy_classifications", ["policy_classification"]},
    {"branch_realized_statuses", ["realized_status"]},
    {"branch_source_activity_ids", ["source_activity_id", "source_activity_ids"]}
  ]
  @branch_comparison_transition_fields [
    {"branch_transition_types", "transition_type"},
    {"branch_transition_categories", "transition_category"},
    {"branch_transition_reasons", "transition_reason"}
  ]
  @branch_comparison_execution_uncertainty_fields [
    {"branch_maneuver_execution_uncertainty_activity_ids", "activity_id"},
    {"branch_maneuver_execution_uncertainty_timeline_ids", "timeline_id"},
    {"branch_maneuver_execution_uncertainty_maneuver_ids", "maneuver_id"},
    {"branch_maneuver_execution_uncertainty_statuses", "execution_uncertainty_status"},
    {"branch_maneuver_execution_uncertainty_sources", "execution_uncertainty_source"}
  ]
  @branch_comparison_execution_uncertainty_maximum_fields [
    {"branch_maneuver_execution_uncertainty_max_timing_3sigma_s", "timing_3sigma_s"},
    {"branch_maneuver_execution_uncertainty_max_delta_v_3sigma_magnitude_km_s",
     "delta_v_3sigma_magnitude_km_s"}
  ]
  @branch_comparison_operational_readiness_fields [
    {"branch_operational_readiness_levels", ["readiness_level"],
     ["readiness_level", "readiness_levels"]},
    {"branch_operational_readiness_import_classifications", ["import_classification"],
     ["import_classification", "import_classifications"]},
    {"branch_operational_readiness_statuses", ["operational_readiness_status"],
     ["operational_readiness_status", "operational_readiness_statuses"]},
    {"branch_operational_readiness_gate_statuses", ["readiness_gate_status"],
     ["readiness_gate_status", "gate_statuses"]},
    {"branch_operational_readiness_gate_classifications", ["readiness_gate_classification"],
     ["readiness_gate_classification", "gate_classifications"]},
    {"branch_operational_readiness_review_required_gate_ids", ["review_required_gate_ids"],
     ["review_required_gate_ids"]},
    {"branch_operational_readiness_analysis_only_gate_ids", ["analysis_only_gate_ids"],
     ["analysis_only_gate_ids"]},
    {"branch_operational_readiness_blocked_gate_ids", ["blocked_gate_ids"], ["blocked_gate_ids"]},
    {"branch_operational_readiness_non_passed_gate_ids", ["non_passed_gate_ids"],
     ["non_passed_gate_ids"]}
  ]
  @branch_comparison_station_reservation_fields [
    {"branch_station_reservation_ids",
     ["station_reservation_id", "reservation_id", "station_calendar_reservation_ids"]},
    {"branch_station_reserved_by",
     ["station_reserved_by", "reserved_by", "station_calendar_reserved_by"]},
    {"branch_station_reservation_statuses",
     ["station_reservation_status", "reservation_status", "station_calendar_reservation_statuses"]},
    {"branch_station_reservation_match_statuses",
     ["station_reservation_match_status", "reservation_match_status"]}
  ]
  @branch_comparison_station_reservation_conflict_fields [
    {"branch_station_reservation_conflict_contact_ids",
     ["contact_id", "source_activity_id", "source_activity_ids"], false},
    {"branch_station_reservation_conflict_reservation_ids",
     ["station_reservation_id", "reservation_id"], false},
    {"branch_station_reservation_conflict_match_statuses",
     ["station_reservation_match_status", "reservation_match_status"], true}
  ]
  @branch_comparison_capacity_pack_contact_map_fields ~w(
    capacity_pack_contact_ids_by_direction
    capacity_pack_selected_contact_ids_by_direction
    capacity_pack_deferred_contact_ids_by_direction
  )
  @branch_comparison_capacity_pack_numeric_map_fields ~w(
    capacity_pack_required_capacity_fraction_by_direction
    capacity_pack_selected_required_capacity_fraction_by_direction
    capacity_pack_deferred_required_capacity_fraction_by_direction
  )

  def validate_branch_comparison_operational_readiness_fields(
        issues,
        path,
        row,
        branch,
        events
      ) do
    readiness_risks =
      branch
      |> map_field("risk_indicators")
      |> list_maps()
      |> Enum.filter(&(map_field(&1, "type") == "operational_readiness_pressure"))

    issues =
      validate_optional_copy(
        issues,
        path <> ".branch_operational_readiness_gate_ids",
        row,
        "branch_operational_readiness_gate_ids",
        branch_event_unique_values(events, ["readiness_gate_id"]),
        "must match the enclosing branch operational-readiness gate IDs"
      )

    Enum.reduce(
      @branch_comparison_operational_readiness_fields,
      issues,
      fn {row_field, event_sources, risk_sources}, acc ->
        event_values = branch_event_unique_values(events, event_sources)
        risk_values = branch_event_unique_values(readiness_risks, risk_sources)
        expected = if risk_values == [], do: event_values, else: risk_values

        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          expected,
          "must match the enclosing branch operational-readiness values"
        )
      end
    )
  end

  def validate_branch_comparison_execution_uncertainty_fields(issues, path, row, events) do
    uncertainty_events =
      events
      |> list_maps()
      |> Enum.filter(&(map_field(&1, "type") == "maneuver_execution_uncertainty_feedback"))

    issues =
      validate_optional_copy(
        issues,
        path <> ".branch_missed_downlink_activity_ids",
        row,
        "branch_missed_downlink_activity_ids",
        branch_event_unique_values(events, [
          "missed_downlink_activity_id",
          "missed_downlink_activity_ids"
        ]),
        "must match the enclosing branch missed-downlink activity IDs"
      )

    issues =
      Enum.reduce(
        @branch_comparison_execution_uncertainty_fields,
        issues,
        fn {row_field, source}, acc ->
          validate_optional_copy(
            acc,
            path <> ".#{row_field}",
            row,
            row_field,
            branch_event_unique_values(uncertainty_events, [source]),
            "must match the enclosing branch execution-uncertainty #{source} values"
          )
        end
      )

    Enum.reduce(
      @branch_comparison_execution_uncertainty_maximum_fields,
      issues,
      fn {row_field, source}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          event_maximum_present(uncertainty_events, source),
          "must match the enclosing branch execution-uncertainty #{source} maximum"
        )
      end
    )
  end

  def validate_branch_comparison_operational_event_fields(issues, path, row, events) do
    issues =
      Enum.reduce(@branch_comparison_operational_event_fields, issues, fn {row_field, sources},
                                                                          acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          branch_event_unique_values(events, sources),
          "must match the enclosing branch operational-event values"
        )
      end)

    issues =
      Enum.reduce(@branch_comparison_transition_fields, issues, fn {row_field, source}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          branch_event_transition_values(events, source),
          "must match the enclosing branch transition values"
        )
      end)

    issues
    |> validate_optional_copy(
      path <> ".branch_requires_operator_review",
      row,
      "branch_requires_operator_review",
      branch_event_requires_operator_review(events),
      "must match the enclosing branch operator-review requirement"
    )
    |> validate_optional_copy(
      path <> ".branch_requires_operator_review_count",
      row,
      "branch_requires_operator_review_count",
      branch_event_operator_review_count(events),
      "must match the enclosing branch operator-review event count"
    )
  end

  def validate_branch_comparison_station_reservation_fields(
        issues,
        path,
        row,
        branch,
        events
      ) do
    issues
    |> then(fn issues ->
      Enum.reduce(
        @branch_comparison_station_reservation_fields,
        issues,
        fn {row_field, sources}, acc ->
          validate_optional_copy(
            acc,
            path <> ".#{row_field}",
            row,
            row_field,
            branch_event_unique_values(events, sources),
            "must match the enclosing branch station-reservation #{row_field}"
          )
        end
      )
    end)
    |> validate_optional_copy(
      path <> ".branch_station_reservation_expiration_statuses",
      row,
      "branch_station_reservation_expiration_statuses",
      branch_station_reservation_expiration_statuses(branch, events),
      "must match the enclosing branch station-reservation expiration pressure risks"
    )
  end

  defp branch_station_reservation_expiration_statuses(branch, events) do
    pressure_statuses =
      branch
      |> Map.get("risk_indicators")
      |> list_maps()
      |> Enum.filter(fn risk ->
        Map.get(risk, "station_reservation_expiration_status") in ["expired", "missing"]
      end)
      |> branch_event_unique_values([
        "station_reservation_expiration_status",
        "station_reservation_expiration_statuses"
      ])

    case pressure_statuses do
      [] ->
        branch_event_unique_values(events, [
          "station_reservation_expiration_status",
          "station_reservation_expiration_statuses"
        ])

      statuses ->
        statuses
    end
  end

  def validate_branch_comparison_station_reservation_conflict_fields(
        issues,
        path,
        row,
        branch,
        events
      ) do
    conflict_events =
      events
      |> list_maps()
      |> Enum.filter(&branch_station_reservation_conflict_event?/1)

    conflict_risks =
      branch
      |> Map.get("risk_indicators")
      |> list_maps()
      |> Enum.filter(&branch_station_reservation_conflict_risk?/1)

    Enum.reduce(
      @branch_comparison_station_reservation_conflict_fields,
      issues,
      fn {row_field, sources, filter_match_statuses?}, acc ->
        event_values =
          conflict_events
          |> branch_event_unique_values(sources)
          |> maybe_filter_branch_station_reservation_conflict_match_statuses(
            filter_match_statuses?
          )

        expected =
          case branch_event_unique_values(conflict_risks, sources) do
            [] -> event_values
            risk_values -> risk_values
          end

        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          expected,
          "must match the enclosing branch station-reservation conflict #{row_field}"
        )
      end
    )
  end

  defp branch_station_reservation_conflict_event?(event) do
    event
    |> List.wrap()
    |> branch_event_unique_values([
      "station_reservation_match_status",
      "reservation_match_status"
    ])
    |> Enum.any?(&branch_station_reservation_conflict_match_status?/1)
  end

  defp branch_station_reservation_conflict_risk?(risk) do
    Map.get(risk, "type") in [
      "downlink_completion_gap",
      "provider_reservation_request_review"
    ] and not is_nil(Map.get(risk, "station_reservation_match_status"))
  end

  defp maybe_filter_branch_station_reservation_conflict_match_statuses(values, true),
    do: Enum.filter(values, &branch_station_reservation_conflict_match_status?/1)

  defp maybe_filter_branch_station_reservation_conflict_match_statuses(values, false),
    do: values

  defp branch_station_reservation_conflict_match_status?(status) when is_binary(status) do
    normalized_status =
      status
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[\s-]+/, "_")

    normalized_status not in ["", "matched", "owner_matched", "owned", "owner"]
  end

  defp branch_station_reservation_conflict_match_status?(_status), do: false

  def validate_branch_comparison_event_downlink_fields(issues, path, row, events) do
    issues
    |> validate_optional_copy(
      path <> ".branch_max_latency_s",
      row,
      "branch_max_latency_s",
      event_maximum_present(events, "max_latency_s"),
      "must match the enclosing branch maximum required latency"
    )
    |> validate_optional_copy(
      path <> ".branch_planned_latency_s",
      row,
      "branch_planned_latency_s",
      event_maximum_present(events, "planned_latency_s"),
      "must match the enclosing branch maximum planned latency"
    )
    |> validate_optional_copy(
      path <> ".branch_required_contacts",
      row,
      "branch_required_contacts",
      event_maximum_present(events, "required_contacts"),
      "must match the enclosing branch maximum required contacts"
    )
    |> validate_optional_copy(
      path <> ".branch_planned_contacts",
      row,
      "branch_planned_contacts",
      event_maximum_present(events, "planned_contacts"),
      "must match the enclosing branch maximum planned contacts"
    )
    |> validate_optional_copy(
      path <> ".branch_required_downlink_mb",
      row,
      "branch_required_downlink_mb",
      event_maximum_present(events, "required_downlink_mb"),
      "must match the enclosing branch maximum required downlink"
    )
    |> validate_optional_copy(
      path <> ".branch_planned_downlink_mb",
      row,
      "branch_planned_downlink_mb",
      event_maximum_present(events, "planned_downlink_mb"),
      "must match the enclosing branch maximum planned downlink"
    )
    |> validate_optional_copy(
      path <> ".branch_actual_downlink_completion_ratio",
      row,
      "branch_actual_downlink_completion_ratio",
      event_minimum_present(events, "actual_downlink_completion_ratio"),
      "must match the enclosing branch minimum actual downlink completion ratio"
    )
  end

  def validate_branch_comparison_capacity_pack_fields(issues, path, row, events) do
    issues
    |> validate_optional_copy(
      path <> ".capacity_pack_group_ids",
      row,
      "capacity_pack_group_ids",
      branch_event_unique_values(events, ["capacity_pack_group_id"]),
      "must match the enclosing branch capacity-pack group IDs"
    )
    |> validate_optional_copy(
      path <> ".capacity_pack_statuses",
      row,
      "capacity_pack_statuses",
      branch_event_unique_values(events, ["capacity_pack_status"]),
      "must match the enclosing branch capacity-pack statuses"
    )
    |> validate_optional_copy(
      path <> ".capacity_pack_min_capacity_fraction",
      row,
      "capacity_pack_min_capacity_fraction",
      event_minimum_present(events, "capacity_pack_capacity_fraction"),
      "must match the enclosing branch minimum capacity-pack capacity fraction"
    )
    |> validate_optional_copy(
      path <> ".capacity_pack_max_used_fraction",
      row,
      "capacity_pack_max_used_fraction",
      event_maximum_present(events, "capacity_pack_used_fraction"),
      "must match the enclosing branch maximum capacity-pack used fraction"
    )
    |> validate_optional_copy(
      path <> ".capacity_pack_max_required_capacity_fraction",
      row,
      "capacity_pack_max_required_capacity_fraction",
      event_maximum_present(events, "required_capacity_fraction"),
      "must match the enclosing branch maximum required capacity fraction"
    )
    |> validate_optional_copy(
      path <> ".capacity_pack_total_required_capacity_fraction",
      row,
      "capacity_pack_total_required_capacity_fraction",
      event_sum_present(events, "required_capacity_fraction"),
      "must match the enclosing branch total required capacity fraction"
    )
    |> validate_optional_copy(
      path <> ".capacity_pack_required_capacity_sources",
      row,
      "capacity_pack_required_capacity_sources",
      branch_event_unique_values(events, ["required_capacity_fraction_source"]),
      "must match the enclosing branch required capacity-fraction sources"
    )
    |> then(fn issues ->
      Enum.reduce(@branch_comparison_capacity_pack_contact_map_fields, issues, fn field, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{field}",
          row,
          field,
          event_merged_string_list_maps(events, field),
          "must match the enclosing branch merged #{field}"
        )
      end)
    end)
    |> then(fn issues ->
      Enum.reduce(@branch_comparison_capacity_pack_numeric_map_fields, issues, fn field, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{field}",
          row,
          field,
          event_merged_numeric_maps(events, field),
          "must match the enclosing branch summed #{field}"
        )
      end)
    end)
  end

  defp branch_event_transition_values(events, field) do
    events
    |> list_maps()
    |> Enum.flat_map(fn event ->
      [map_field(event, field), event |> map_field("status_transition") |> map_field(field)]
    end)
    |> Enum.flat_map(&List.wrap/1)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp branch_event_requires_operator_review(events) do
    values =
      events
      |> list_maps()
      |> Enum.map(&branch_event_operator_review_value/1)
      |> Enum.filter(&is_boolean/1)

    cond do
      Enum.any?(values, &(&1 == true)) -> true
      values != [] -> false
      true -> nil
    end
  end

  defp branch_event_operator_review_count(events) do
    count =
      events
      |> list_maps()
      |> Enum.count(&(branch_event_operator_review_value(&1) == true))

    if count > 0, do: count
  end

  defp branch_event_operator_review_value(event) do
    [
      map_field(event, "requires_operator_review"),
      event
      |> map_field("status_transition")
      |> map_field("requires_operator_review")
    ]
    |> Enum.map(&event_boolean/1)
    |> Enum.find(&is_boolean/1)
  end

  defp event_boolean(value) when is_boolean(value), do: value

  defp event_boolean(value) when is_number(value) do
    cond do
      value == 1 -> true
      value == 0 -> false
      true -> nil
    end
  end

  defp event_boolean(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      token when token in ["true", "1", "yes", "y"] -> true
      token when token in ["false", "0", "no", "n"] -> false
      _token -> nil
    end
  end

  defp event_boolean(_value), do: nil

  defp event_sum_present(events, field) do
    events
    |> event_numeric_values(field)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp event_merged_string_list_maps(events, field) when is_list(events) do
    events
    |> Enum.map(&map_field(&1, field))
    |> Enum.filter(&is_map/1)
    |> Enum.reduce(%{}, fn map, acc ->
      Enum.reduce(map, acc, fn {key, value}, inner ->
        values =
          value
          |> List.wrap()
          |> Enum.filter(&(is_binary(&1) and &1 != ""))

        Map.update(inner, key, values, fn existing ->
          (List.wrap(existing) ++ values)
          |> Enum.uniq()
          |> Enum.sort()
        end)
      end)
    end)
    |> Map.new(fn {key, values} -> {key, Enum.sort(Enum.uniq(values))} end)
  end

  defp event_merged_string_list_maps(_events, _field), do: %{}

  defp event_merged_numeric_maps(events, field) when is_list(events) do
    events
    |> Enum.map(&map_field(&1, field))
    |> Enum.filter(&is_map/1)
    |> Enum.reduce(%{}, fn map, acc ->
      Enum.reduce(map, acc, fn {key, value}, inner ->
        case event_number(value) do
          nil -> inner
          number -> Map.update(inner, key, number, &(&1 + number))
        end
      end)
    end)
  end

  defp event_merged_numeric_maps(_events, _field), do: %{}
end
