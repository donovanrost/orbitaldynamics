defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.EventSummary do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for the branch comparison target identity and the event summary rows.
  """

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.EventFacets
  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support
  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.TimelineFacets

  @branch_comparison_mission_identity_fields [
    {"branch_scenario_ids", ["scenario_id"]},
    {"branch_target_ids", ["target_id"]},
    {"branch_collection_ids", ["collection_id", "collection_ids"]},
    {"branch_product_ids", ["product_id", "product_ids"]},
    {"branch_payload_ids", ["payload_id", "payload_ids"]},
    {"branch_instrument_ids", ["instrument_id", "instrument_ids"]},
    {"branch_objective_ids", ["objective_id", "objective_ids"]},
    {"branch_objective_types", ["objective_type"]},
    {"branch_objective_statuses", ["objective_status"]},
    {"branch_source_objective_statuses", ["source_objective_status"]}
  ]
  @branch_comparison_source_window_fields ~w(
    branch_source_window_ids
    branch_source_window_count
    branch_source_window_bounds
    branch_source_window_bound_count
    branch_untimed_source_window_ids
    branch_untimed_source_window_count
    branch_partially_timed_source_window_ids
    branch_partially_timed_source_window_count
    branch_source_window_timing_coverage_status
  )
  @branch_comparison_target_identity_fields ~w(
    target_branch_base_id
    target_branch_identity
  )
  @branch_comparison_station_calendar_fields [
    {"branch_station_calendar_entry_ids",
     ["station_calendar_entry_id", "station_calendar_entry_ids"]},
    {"branch_station_calendar_provider_ids",
     ["station_calendar_provider_id", "station_calendar_provider_ids"]},
    {"branch_station_calendar_provider_entry_ids",
     ["station_calendar_provider_entry_id", "station_calendar_provider_entry_ids"]},
    {"branch_station_calendar_directions",
     ["station_calendar_direction", "station_calendar_directions"]},
    {"branch_station_calendar_statuses", ["station_calendar_status", "calendar_status"]},
    {"branch_station_calendar_trust_boundary_statuses",
     ["station_calendar_trust_boundary_status"]}
  ]

  def validate(issues, artifact) do
    issues
    |> validate_branch_comparison_target_identity(artifact)
    |> validate_branch_comparison_event_summary(artifact)
  end

  defp validate_branch_comparison_target_identity(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_target_identity_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_target_identity(issues, _artifact), do: issues

  defp validate_branch_comparison_target_identity_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"
    metadata = branch |> map_value("provenance") |> map_value("branch_metadata")

    Enum.reduce(@branch_comparison_target_identity_fields, issues, fn field, acc ->
      validate_optional_copy(
        acc,
        path <> ".#{field}",
        row,
        field,
        Map.get(metadata, field),
        "must match the enclosing branch provenance branch_metadata.#{field}"
      )
    end)
  end

  defp validate_branch_comparison_event_summary(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_event_summary_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_event_summary(issues, _artifact), do: issues

  defp validate_branch_comparison_event_summary_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"
    events = Map.get(branch, "events", [])

    issues
    |> validate_optional_copy(
      path <> ".branch_event_count",
      row,
      "branch_event_count",
      list_length(events),
      "must match the enclosing branch event count"
    )
    |> validate_optional_copy(
      path <> ".branch_event_types",
      row,
      "branch_event_types",
      branch_event_types(events),
      "must match the enclosing branch event types"
    )
    |> validate_optional_copy(
      path <> ".combined_source_branch_ids",
      row,
      "combined_source_branch_ids",
      branch_combined_source_branch_ids(events),
      "must match the enclosing branch event source-branch IDs"
    )
    |> validate_optional_copy(
      path <> ".branch_event_trust_boundary_status_counts",
      row,
      "branch_event_trust_boundary_status_counts",
      branch_event_trust_boundary_status_counts(events),
      "must match the enclosing branch event trust-boundary status counts"
    )
    |> validate_optional_copy(
      path <> ".branch_earliest_starts_at_s",
      row,
      "branch_earliest_starts_at_s",
      event_minimum_present(events, "starts_at_s"),
      "must match the enclosing branch earliest event start"
    )
    |> validate_optional_copy(
      path <> ".branch_latest_ends_at_s",
      row,
      "branch_latest_ends_at_s",
      event_maximum_present(events, "ends_at_s"),
      "must match the enclosing branch latest event end"
    )
    |> validate_optional_copy(
      path <> ".branch_station_availabilities",
      row,
      "branch_station_availabilities",
      branch_event_station_availabilities(events),
      "must match the enclosing branch station availabilities"
    )
    |> validate_optional_copy(
      path <> ".branch_station_contention_statuses",
      row,
      "branch_station_contention_statuses",
      branch_event_unique_values(events, ["station_contention_status", "contention_status"]),
      "must match the enclosing branch station contention statuses"
    )
    |> validate_optional_copy(
      path <> ".branch_ground_station_ids",
      row,
      "branch_ground_station_ids",
      branch_event_unique_values(events, ["ground_station_id", "station_id"]),
      "must match the enclosing branch ground-station IDs"
    )
    |> validate_optional_copy(
      path <> ".branch_directions",
      row,
      "branch_directions",
      branch_event_unique_values(events, ["direction"]),
      "must match the enclosing branch directions"
    )
    |> validate_branch_comparison_source_window_fields(path, row, events)
    |> validate_branch_comparison_operational_event_fields(path, row, events)
    |> validate_branch_comparison_execution_uncertainty_fields(path, row, events)
    |> validate_branch_comparison_operational_readiness_fields(path, row, branch, events)
    |> validate_branch_comparison_mission_identity_fields(path, row, events)
    |> validate_branch_comparison_station_calendar_fields(path, row, events)
    |> validate_branch_comparison_station_reservation_fields(path, row, branch, events)
    |> validate_branch_comparison_station_reservation_conflict_fields(
      path,
      row,
      branch,
      events
    )
    |> validate_branch_comparison_event_quality_fields(path, row, events)
    |> validate_branch_comparison_event_downlink_fields(path, row, events)
    |> validate_branch_comparison_capacity_pack_fields(path, row, events)
    |> validate_branch_comparison_timeline_integrity_fields(path, row, events)
    |> validate_branch_comparison_timeline_dependency_impact_fields(path, row, events)
    |> validate_branch_comparison_timeline_publication_fields(path, row, branch, events)
    |> validate_branch_comparison_timeline_lifecycle_state_fields(path, row, branch, events)
    |> validate_branch_comparison_timeline_activity_lifecycle_state_fields(
      path,
      row,
      branch,
      events
    )
    |> validate_branch_comparison_timeline_activity_precondition_fields(path, row, events)
    |> validate_branch_comparison_timeline_preservation_fields(path, row, events)
  end

  defp validate_branch_comparison_source_window_fields(issues, path, row, events) do
    expected = branch_source_window_context(events)

    Enum.reduce(@branch_comparison_source_window_fields, issues, fn field, acc ->
      validate_optional_copy(
        acc,
        path <> ".#{field}",
        row,
        field,
        Map.get(expected, field),
        "must match the enclosing branch source-window context"
      )
    end)
  end

  defp validate_branch_comparison_mission_identity_fields(issues, path, row, events) do
    Enum.reduce(@branch_comparison_mission_identity_fields, issues, fn {row_field, sources},
                                                                       acc ->
      validate_optional_copy(
        acc,
        path <> ".#{row_field}",
        row,
        row_field,
        branch_event_unique_values(events, sources),
        "must match the enclosing branch mission identity values"
      )
    end)
  end

  defp validate_branch_comparison_station_calendar_fields(issues, path, row, events) do
    Enum.reduce(@branch_comparison_station_calendar_fields, issues, fn {row_field, sources},
                                                                       acc ->
      validate_optional_copy(
        acc,
        path <> ".#{row_field}",
        row,
        row_field,
        branch_event_unique_values(events, sources),
        "must match the enclosing branch station-calendar #{row_field}"
      )
    end)
  end

  defp validate_branch_comparison_event_quality_fields(issues, path, row, events) do
    issues
    |> validate_optional_copy(
      path <> ".branch_image_quality_min_score",
      row,
      "branch_image_quality_min_score",
      event_minimum_present(events, "image_quality_score"),
      "must match the enclosing branch minimum image-quality score"
    )
    |> validate_optional_copy(
      path <> ".branch_image_quality_statuses",
      row,
      "branch_image_quality_statuses",
      branch_event_unique_values(events, ["image_quality_status"]),
      "must match the enclosing branch image-quality statuses"
    )
    |> validate_optional_copy(
      path <> ".branch_image_quality_sources",
      row,
      "branch_image_quality_sources",
      branch_event_unique_values(events, ["image_quality_source"]),
      "must match the enclosing branch image-quality sources"
    )
    |> validate_optional_copy(
      path <> ".branch_cloud_cover_max_fraction",
      row,
      "branch_cloud_cover_max_fraction",
      event_maximum_present(events, "cloud_cover_fraction"),
      "must match the enclosing branch maximum cloud-cover fraction"
    )
    |> validate_optional_copy(
      path <> ".branch_blur_max_score",
      row,
      "branch_blur_max_score",
      event_maximum_present(events, "blur_score"),
      "must match the enclosing branch maximum blur score"
    )
  end

  defp branch_combined_source_branch_ids(events) do
    events
    |> list_maps()
    |> Enum.flat_map(fn event ->
      event
      |> Map.get("source_branch_ids", List.wrap(Map.get(event, "source_branch_id")))
      |> List.wrap()
    end)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp branch_source_window_context(events) do
    source_window_ids =
      branch_event_unique_values(events, ["source_window_id", "source_window_ids"])

    source_window_bounds = branch_source_window_bounds(events)
    bounded_source_window_ids = Enum.map(source_window_bounds, & &1["source_window_id"])
    untimed_source_window_ids = source_window_ids -- bounded_source_window_ids

    partially_timed_source_window_ids =
      Enum.flat_map(source_window_bounds, fn bound ->
        has_start = is_number(bound["earliest_starts_at_s"])
        has_end = is_number(bound["latest_ends_at_s"])

        if has_start != has_end, do: [bound["source_window_id"]], else: []
      end)

    complete_source_window_bound_count =
      Enum.count(source_window_bounds, fn bound ->
        is_number(bound["earliest_starts_at_s"]) and
          is_number(bound["latest_ends_at_s"])
      end)

    source_window_timing_coverage_status =
      cond do
        source_window_ids == [] -> nil
        source_window_bounds == [] -> "untimed"
        complete_source_window_bound_count == length(source_window_ids) -> "complete"
        true -> "partial"
      end

    %{
      "branch_source_window_ids" => source_window_ids,
      "branch_source_window_count" => optional_count(source_window_ids, source_window_ids),
      "branch_source_window_bounds" => source_window_bounds,
      "branch_source_window_bound_count" =>
        optional_count(source_window_ids, source_window_bounds),
      "branch_untimed_source_window_ids" => untimed_source_window_ids,
      "branch_untimed_source_window_count" =>
        optional_count(source_window_ids, untimed_source_window_ids),
      "branch_partially_timed_source_window_ids" => partially_timed_source_window_ids,
      "branch_partially_timed_source_window_count" =>
        optional_count(source_window_ids, partially_timed_source_window_ids),
      "branch_source_window_timing_coverage_status" => source_window_timing_coverage_status
    }
  end

  defp branch_source_window_bounds(events) do
    events
    |> list_maps()
    |> Enum.reduce(%{}, fn event, bounds_by_id ->
      source_window_ids =
        branch_event_unique_values([event], ["source_window_id", "source_window_ids"])

      earliest_starts_at_s = event_number(map_field(event, "starts_at_s"))
      latest_ends_at_s = event_number(map_field(event, "ends_at_s"))

      if source_window_ids == [] or
           (is_nil(earliest_starts_at_s) and is_nil(latest_ends_at_s)) do
        bounds_by_id
      else
        Enum.reduce(source_window_ids, bounds_by_id, fn source_window_id, acc ->
          Map.update(
            acc,
            source_window_id,
            source_window_bound(source_window_id, earliest_starts_at_s, latest_ends_at_s),
            fn bound ->
              bound
              |> put_source_window_minimum("earliest_starts_at_s", earliest_starts_at_s)
              |> put_source_window_maximum("latest_ends_at_s", latest_ends_at_s)
            end
          )
        end)
      end
    end)
    |> Map.values()
    |> Enum.sort_by(& &1["source_window_id"])
  end

  defp source_window_bound(source_window_id, earliest_starts_at_s, latest_ends_at_s) do
    %{"source_window_id" => source_window_id}
    |> put_source_window_minimum("earliest_starts_at_s", earliest_starts_at_s)
    |> put_source_window_maximum("latest_ends_at_s", latest_ends_at_s)
  end

  defp put_source_window_minimum(bound, _field, nil), do: bound

  defp put_source_window_minimum(bound, field, value) do
    Map.update(bound, field, value, &min(&1, value))
  end

  defp put_source_window_maximum(bound, _field, nil), do: bound

  defp put_source_window_maximum(bound, field, value) do
    Map.update(bound, field, value, &max(&1, value))
  end

  defp optional_count([], _values), do: nil

  defp optional_count(_source_window_ids, values), do: length(values)

  defp branch_event_station_availabilities(events) when is_list(events) do
    events
    |> Enum.map(fn event ->
      cond do
        is_map(event) and Map.has_key?(event, "station_availability") ->
          map_field(event, "station_availability")

        is_map(event) and Map.has_key?(event, "availability") ->
          map_field(event, "availability")

        true ->
          station_availability_for_event_type(map_field(event, "type"))
      end
    end)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp branch_event_station_availabilities(_events), do: []

  defp station_availability_for_event_type("ground_station_outage"), do: "unavailable"

  defp station_availability_for_event_type("ground_station_reserved"), do: "reserved"

  defp station_availability_for_event_type(_type), do: nil

  defp branch_event_types(events) when is_list(events) do
    events
    |> Enum.map(&map_field(&1, "type"))
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp branch_event_types(_events), do: []

  defp branch_event_trust_boundary_status_counts(events) when is_list(events) do
    events
    |> Enum.map(&branch_event_trust_boundary_status/1)
    |> Enum.frequencies()
  end

  defp branch_event_trust_boundary_status_counts(_events), do: %{}

  defp branch_event_trust_boundary_status(event) do
    trust_boundary =
      [
        map_field(event, "trust_boundary"),
        event |> map_field("provenance") |> map_field("trust_boundary")
      ]
      |> Enum.find(&(is_binary(&1) and &1 != ""))

    if is_binary(trust_boundary), do: "declared", else: "missing"
  end
end
