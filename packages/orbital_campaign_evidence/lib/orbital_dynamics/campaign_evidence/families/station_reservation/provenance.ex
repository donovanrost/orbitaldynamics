defmodule OrbitalDynamics.CampaignEvidence.Families.StationReservation.Provenance do
  @moduledoc """
  The provenance stage of the family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project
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

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "station_reservation_report",
      name: "station_reservation",
      replay: %{
        contract: "station_reservation_report.v2",
        assumptions: [
          "provider_reservation",
          "station_calendar_mutation",
          "schedule_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [{:merge, &fields/1}]
      },
      projection: %{
        prefix: "source_report_station_reservation_",
        identity: true,
        flags: ~w(
          branch_local_station_reservation_pressure branch_local_reservation_review_pressure
          branch_local_reservation_owner_pressure branch_local_reservation_expiration_pressure
          branch_local_reservation_hold_pressure branch_local_provider_contention_pressure
          branch_local_reservation_hold_import_readiness_pressure
        ),
        fields:
          [
            {"evidence_row_count", :all_families_count, "station_reservation_evidence_row_count"},
            {"expiration_evidence_row_count", :all_families_count,
             "station_reservation_expiration_evidence_row_count"},
            {"evidence_row_counts_by_family", :counts_by_family,
             "station_reservation_evidence_row_count"},
            {"expiration_evidence_row_counts_by_family", :counts_by_family,
             "station_reservation_expiration_evidence_row_count"},
            {"affected_contact_count", :count},
            {"reservation_review_count", :count},
            {"source_summary_model_counts", :merge_count_maps},
            {"source_summary_schema_contract_counts", :merge_count_maps},
            {"source_artifact_type_counts", :merge_count_maps},
            {"direction_counts", :merge_count_maps},
            {"contact_ids_by_direction", :merge_string_list_maps},
            {"direction_routing", :field},
            {"affected_contact_ids", :merge_string_lists},
            {"contact_ids_by_match_status", :merge_string_list_maps},
            {"contact_ids_by_status", :merge_string_list_maps},
            {"expires_at_s", :merge_numeric_lists, "reservation_expires_at_s"},
            {"earliest_expires_at_s", :numeric_min, "earliest_reservation_expires_at_s"},
            {"match_status_counts", :merge_count_maps, "station_reservation_match_status_counts"},
            {"status_counts", :merge_count_maps, "reservation_status_counts"},
            {"ids", :merge_string_lists, "reservation_ids"},
            {"ids_by_match_status", :merge_string_list_maps, "reservation_ids_by_match_status"},
            {"ids_by_status", :merge_string_list_maps, "reservation_ids_by_status"},
            {"reserved_by_counts", :merge_count_maps},
            {"contact_ids_by_reserved_by", :merge_string_list_maps},
            {"ids_by_reserved_by", :merge_string_list_maps, "reservation_ids_by_reserved_by"},
            {"hold_count", :count, "reservation_hold_count"},
            {"affected_contact_hold_count", :count, "affected_contact_reservation_hold_count"},
            {"provider_calendar_contention_hold_count", :count},
            {"hold_review_status_counts", :merge_count_maps,
             "reservation_hold_review_status_counts"},
            {"hold_expiration_count", :count, "reservation_hold_expiration_count"},
            {"earliest_hold_expires_at_s", :numeric_min,
             "earliest_reservation_hold_expires_at_s"},
            {"hold_expiration_status_counts", :merge_count_maps,
             "reservation_hold_expiration_status_counts"},
            {"hold_status_counts", :merge_count_maps, "reservation_hold_status_counts"},
            {"hold_import_readiness_status_counts", :merge_count_maps,
             "reservation_hold_import_readiness_status_counts"},
            {"hold_import_classification_counts", :merge_count_maps,
             "reservation_hold_import_classification_counts"},
            {"hold_ready_for_import_count", :count, "reservation_hold_ready_for_import_count"},
            {"hold_review_required_before_import_count", :count,
             "reservation_hold_review_required_before_import_count"},
            {"hold_no_import_required_count", :count,
             "reservation_hold_no_import_required_count"},
            {"hold_import_status_counts", :merge_count_maps,
             "reservation_hold_import_status_counts"},
            {"hold_required_import_action_counts", :merge_count_maps,
             "required_import_action_counts"},
            {"hold_ids", :merge_string_lists, "reservation_hold_ids"},
            {"hold_ids_by_import_status", :merge_string_list_maps,
             "reservation_hold_ids_by_import_status"},
            {"hold_ids_by_required_import_action", :merge_string_list_maps,
             "reservation_hold_ids_by_required_import_action"},
            {"hold_ids_by_expiration_status", :merge_string_list_maps,
             "reservation_hold_ids_by_expiration_status"},
            {"hold_ids_by_status", :merge_string_list_maps, "reservation_hold_ids_by_status"},
            {"hold_ids_by_reserved_by", :merge_string_list_maps,
             "reservation_hold_ids_by_reserved_by"},
            {"hold_ids_by_row_type", :merge_string_list_maps, "reservation_hold_ids_by_row_type"},
            {"hold_ids_by_direction", :merge_string_list_maps,
             "reservation_hold_ids_by_direction"},
            {"hold_contact_ids_by_import_status", :merge_string_list_maps,
             "reservation_hold_contact_ids_by_import_status"},
            {"hold_contact_ids_by_expiration_status", :merge_string_list_maps,
             "reservation_hold_contact_ids_by_expiration_status"},
            {"hold_contact_ids_by_direction", :merge_string_list_maps,
             "reservation_hold_contact_ids_by_direction"},
            {"hold_review_contact_ids", :merge_string_lists,
             "reservation_hold_review_contact_ids"}
          ] ++ provider_contention_projection()
      }
    }
  end

  defp provider_contention_projection do
    counts = ~w(provider_counts ground_station_counts)
    lists = ~w(group_ids source_entry_ids provider_entry_ids)

    id_maps =
      ~w(provider_entry_ids_by_provider provider_entry_ids_by_ground_station provider_entry_ids_by_direction)

    [{"provider_calendar_contention_group_count", :count}] ++
      Enum.map(lists, &{"provider_calendar_contention_" <> &1, :merge_string_lists}) ++
      Enum.map(counts, &{"provider_calendar_contention_" <> &1, :merge_count_maps}) ++
      Enum.map(id_maps, &{"provider_calendar_contention_" <> &1, :merge_string_list_maps})
  end

  defp fields(reservation_summary) do
    affected_contact_count = Project.integer(reservation_summary, "affected_contact_count")
    provider_contention = provider_contention_fields(reservation_summary)
    reservation_review_count = Project.integer(reservation_summary, "reservation_review_count")
    hold = hold_fields(reservation_summary)
    reservation = reservation_fields(reservation_summary)

    reservation_evidence_count =
      Project.integer(reservation_summary, "station_reservation_evidence_row_count")

    expiration_evidence_count =
      Project.integer(reservation_summary, "station_reservation_expiration_evidence_row_count")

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
      "affected_contact_count" => affected_contact_count,
      "reservation_review_count" => reservation_review_count,
      "station_reservation_evidence_row_count" => reservation_evidence_count,
      "station_reservation_expiration_evidence_row_count" => expiration_evidence_count,
      "branch_local_station_reservation_pressure" => station_reservation_pressure,
      "branch_local_reservation_review_pressure" => review_pressure,
      "branch_local_reservation_owner_pressure" => owner_pressure,
      "branch_local_reservation_expiration_pressure" => expiration_pressure,
      "branch_local_reservation_hold_pressure" => if(hold_pressure, do: true),
      "branch_local_provider_contention_pressure" =>
        provider_contention_pressure?(provider_contention),
      "branch_local_reservation_hold_import_readiness_pressure" =>
        if(hold_import_readiness_pressure, do: true)
    }
    |> Map.merge(reservation)
    |> Map.merge(provider_contention)
    |> Map.merge(hold)
  end

  defp provider_contention_fields(summary) do
    summary
    |> copy_fields(@provider_contention_lists, [])
    |> Map.merge(copy_fields(summary, @provider_contention_maps, %{}))
    |> Map.put(
      "provider_calendar_contention_group_count",
      Project.integer(summary, "provider_calendar_contention_group_count")
    )
  end

  defp hold_fields(summary) do
    summary
    |> copy_fields(@hold_values, nil)
    |> Map.merge(
      Map.new(@hold_counts, fn field ->
        {field, if(Map.has_key?(summary, field), do: Project.integer(summary, field))}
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

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
