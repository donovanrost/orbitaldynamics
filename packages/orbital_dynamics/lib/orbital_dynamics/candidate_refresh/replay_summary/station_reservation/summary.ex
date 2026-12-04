defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.StationReservation.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @reservation_lists ~w(affected_contact_ids reservation_expires_at_s reservation_ids)

  @reservation_maps ~w(
    contact_ids_by_match_status contact_ids_by_status direction_counts contact_ids_by_direction
    station_reservation_match_status_counts reservation_status_counts
    reservation_ids_by_match_status reservation_ids_by_status
    reserved_by_counts contact_ids_by_reserved_by reservation_ids_by_reserved_by
  )

  @source_count_maps ~w(source_summary_model_counts source_summary_schema_contract_counts source_artifact_type_counts)

  @provider_contention_lists ~w(
    provider_calendar_contention_group_ids provider_calendar_contention_source_entry_ids
    provider_calendar_contention_provider_entry_ids
  )

  @provider_contention_maps ~w(
    provider_calendar_contention_provider_counts provider_calendar_contention_ground_station_counts
    provider_calendar_contention_provider_entry_ids_by_provider
    provider_calendar_contention_provider_entry_ids_by_ground_station
    provider_calendar_contention_provider_entry_ids_by_direction
  )

  @hold_counts ~w(
    reservation_hold_count affected_contact_reservation_hold_count
    provider_calendar_contention_hold_count reservation_hold_expiration_count
    reservation_hold_ready_for_import_count reservation_hold_review_required_before_import_count
    reservation_hold_no_import_required_count
  )

  @hold_values ~w(
    reservation_hold_review_status_counts reservation_hold_expiration_status_counts
    reservation_hold_status_counts reservation_hold_import_readiness_status_counts
    reservation_hold_import_classification_counts reservation_hold_import_status_counts
    reservation_hold_ids reservation_hold_ids_by_import_status
    reservation_hold_ids_by_required_import_action reservation_hold_ids_by_expiration_status
    reservation_hold_ids_by_status reservation_hold_ids_by_reserved_by
    reservation_hold_ids_by_row_type reservation_hold_ids_by_direction
    reservation_hold_contact_ids_by_import_status
    reservation_hold_contact_ids_by_expiration_status reservation_hold_contact_ids_by_direction
    reservation_hold_review_contact_ids
  )

  @route_lists ["contact_ids", "reservation_hold_ids", "reservation_hold_contact_ids"]

  def summary(reservation_summary, summary_source, replay_scope) do
    affected_contact_count = summary_integer(reservation_summary, "affected_contact_count")
    provider_contention = provider_contention_fields(reservation_summary)
    reservation_review_count = summary_integer(reservation_summary, "reservation_review_count")
    hold = hold_fields(reservation_summary)
    reservation = reservation_fields(reservation_summary)

    reservation_evidence_count =
      summary_integer(reservation_summary, "station_reservation_evidence_row_count")

    expiration_evidence_count =
      summary_integer(reservation_summary, "station_reservation_expiration_evidence_row_count")

    # The pressure checks below keep their original order: a check that reads a
    # malformed value raises only if the checks before it were all false.
    expiration_pressure =
      expiration_evidence_count > 0 or reservation["reservation_expires_at_s"] != [] or
        not is_nil(reservation["earliest_reservation_expires_at_s"])

    hold_pressure = hold_pressure?(hold)
    hold_import_readiness_pressure = hold_import_readiness_pressure?(hold)

    station_reservation_pressure =
      reservation_evidence_count > 0 or affected_contact_count > 0 or
        reservation["affected_contact_ids"] != [] or
        maps_present?(
          reservation,
          ~w(contact_ids_by_match_status contact_ids_by_status direction_counts contact_ids_by_direction direction_routing)
        ) or
        reservation_review_count > 0 or
        provider_contention_station_reservation_pressure?(provider_contention) or
        reservation["reservation_ids"] != [] or
        maps_present?(
          reservation,
          ~w(station_reservation_match_status_counts reservation_status_counts reservation_ids_by_match_status reservation_ids_by_status reserved_by_counts contact_ids_by_reserved_by reservation_ids_by_reserved_by)
        ) or
        expiration_pressure or hold_station_reservation_pressure?(hold)

    review_pressure =
      reservation_review_count > 0 or
        maps_present?(
          reservation,
          ~w(station_reservation_match_status_counts reservation_ids_by_match_status contact_ids_by_match_status contact_ids_by_status direction_counts contact_ids_by_direction direction_routing)
        )

    owner_pressure =
      maps_present?(
        reservation,
        ~w(reserved_by_counts contact_ids_by_reserved_by reservation_ids_by_reserved_by)
      )

    %{
      "model" => "artifact_only_candidate_refresh_station_reservation_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(reservation_summary, "station_reservation_report.v1"),
      "source_report_count" => summary_integer(reservation_summary, "count"),
      "source_report_row_count" => summary_integer(reservation_summary, "row_count"),
      "source_report_paths" => Map.get(reservation_summary, "paths", []),
      "affected_contact_count" => affected_contact_count,
      "reservation_review_count" => reservation_review_count,
      "station_reservation_evidence_row_count" => reservation_evidence_count,
      "station_reservation_expiration_evidence_row_count" => expiration_evidence_count,
      "trust_boundary_status" => Map.get(reservation_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(reservation_summary, "trust_boundaries", []),
      "branch_local_station_reservation_pressure" => station_reservation_pressure,
      "branch_local_reservation_review_pressure" => review_pressure,
      "branch_local_reservation_owner_pressure" => owner_pressure,
      "branch_local_reservation_expiration_pressure" => expiration_pressure,
      "branch_local_reservation_hold_pressure" => if(hold_pressure, do: true),
      "branch_local_provider_contention_pressure" =>
        provider_contention_pressure?(provider_contention),
      "branch_local_reservation_hold_import_readiness_pressure" =>
        if(hold_import_readiness_pressure, do: true),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_station_reservation_replay_summary",
        "provider_reservation" => "not_performed_by_summary",
        "station_calendar_mutation" => "not_performed_by_summary",
        "schedule_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_station_reservation_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(reservation)
    |> Map.merge(provider_contention)
    |> Map.merge(hold)
    |> compact_map()
  end

  defp provider_contention_fields(summary) do
    summary
    |> copy_fields(@provider_contention_lists, [])
    |> Map.merge(copy_fields(summary, @provider_contention_maps, %{}))
    |> Map.put(
      "provider_calendar_contention_group_count",
      summary_integer(summary, "provider_calendar_contention_group_count")
    )
  end

  defp hold_fields(summary) do
    summary
    |> copy_fields(@hold_values, nil)
    |> Map.merge(
      Map.new(@hold_counts, fn field ->
        {field, if(Map.has_key?(summary, field), do: summary_integer(summary, field))}
      end)
    )
    |> Map.merge(%{
      "earliest_reservation_hold_expires_at_s" =>
        numeric_value(Map.get(summary, "earliest_reservation_hold_expires_at_s")),
      "reservation_hold_required_import_action_counts" =>
        Map.get(summary, "required_import_action_counts")
    })
  end

  defp reservation_fields(summary) do
    summary
    |> copy_fields(@reservation_lists, [])
    |> Map.merge(copy_fields(summary, @reservation_maps, %{}))
    |> Map.merge(Map.new(@source_count_maps, &{&1, non_empty_map(Map.get(summary, &1, %{}))}))
    |> Map.merge(%{
      "direction_routing" =>
        summary |> Map.get("direction_routing", %{}) |> normalize_direction_routing(),
      "earliest_reservation_expires_at_s" =>
        numeric_value(Map.get(summary, "earliest_reservation_expires_at_s"))
    })
  end

  defp copy_fields(summary, fields, default),
    do: Map.new(fields, &{&1, Map.get(summary, &1, default)})

  defp provider_contention_pressure?(fields) do
    provider_contention_station_reservation_pressure?(fields) or
      optional_maps_present?(
        fields,
        ~w(provider_calendar_contention_provider_counts provider_calendar_contention_ground_station_counts)
      )
  end

  defp provider_contention_station_reservation_pressure?(fields) do
    (fields["provider_calendar_contention_group_count"] || 0) > 0 or
      fields["provider_calendar_contention_group_ids"] != [] or
      fields["provider_calendar_contention_source_entry_ids"] != [] or
      fields["provider_calendar_contention_provider_entry_ids"] != [] or
      optional_maps_present?(
        fields,
        ~w(provider_calendar_contention_provider_entry_ids_by_provider provider_calendar_contention_provider_entry_ids_by_ground_station provider_calendar_contention_provider_entry_ids_by_direction)
      )
  end

  defp hold_pressure?(hold) do
    positive?(
      hold,
      ~w(reservation_hold_count affected_contact_reservation_hold_count provider_calendar_contention_hold_count reservation_hold_expiration_count)
    ) or
      not is_nil(hold["earliest_reservation_hold_expires_at_s"]) or
      optional_maps_present?(
        hold,
        ~w(reservation_hold_review_status_counts reservation_hold_expiration_status_counts reservation_hold_status_counts)
      ) or
      (hold["reservation_hold_ids"] || []) != [] or
      optional_maps_present?(
        hold,
        ~w(reservation_hold_ids_by_direction reservation_hold_ids_by_expiration_status reservation_hold_ids_by_status reservation_hold_ids_by_reserved_by reservation_hold_ids_by_row_type reservation_hold_contact_ids_by_direction reservation_hold_contact_ids_by_expiration_status)
      ) or
      (hold["reservation_hold_review_contact_ids"] || []) != []
  end

  defp hold_import_readiness_pressure?(hold) do
    hold_pressure?(hold) or
      (hold["reservation_hold_review_required_before_import_count"] || 0) > 0 or
      optional_maps_present?(
        hold,
        ~w(reservation_hold_import_readiness_status_counts reservation_hold_import_status_counts reservation_hold_required_import_action_counts reservation_hold_ids_by_import_status reservation_hold_ids_by_required_import_action reservation_hold_ids_by_direction reservation_hold_contact_ids_by_import_status reservation_hold_contact_ids_by_direction)
      )
  end

  defp hold_station_reservation_pressure?(hold) do
    (hold["reservation_hold_count"] || 0) > 0 or
      (hold["reservation_hold_ids"] || []) != [] or
      optional_maps_present?(
        hold,
        ~w(reservation_hold_import_status_counts reservation_hold_required_import_action_counts reservation_hold_ids_by_direction reservation_hold_contact_ids_by_direction)
      )
  end

  # `maps_present?/2` raises on a non-map value; `optional_maps_present?/2` treats
  # nil as empty. Both stop at the first present map.
  defp maps_present?(fields, keys), do: Enum.any?(keys, &(map_size(fields[&1]) > 0))

  defp optional_maps_present?(fields, keys),
    do: Enum.any?(keys, &(map_size(fields[&1] || %{}) > 0))

  defp positive?(fields, keys), do: Enum.any?(keys, &((fields[&1] || 0) > 0))

  defp normalize_direction_routing(%{} = direction_routing) do
    Map.new(direction_routing, fn {direction, route} -> {direction, normalize_route(route)} end)
  end

  defp normalize_direction_routing(_direction_routing), do: %{}

  defp normalize_route(%{} = route) do
    Enum.reduce(@route_lists, route, fn field, acc ->
      Map.update(acc, field, [], &normalize_route_list/1)
    end)
  end

  defp normalize_route(_route), do: %{}

  defp normalize_route_list(%{}), do: []
  defp normalize_route_list(values) when is_list(values), do: values
  defp normalize_route_list(nil), do: []
  defp normalize_route_list(value), do: [value]

  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  defp compact_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
