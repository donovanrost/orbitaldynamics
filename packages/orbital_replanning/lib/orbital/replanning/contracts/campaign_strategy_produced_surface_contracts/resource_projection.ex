defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.ResourceProjection do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for the branch comparison resource projection summary, aggregates, availability, peaks and first resource pressure context.
  """

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support

  @branch_comparison_resource_projection_minimum_fields [
    {"projected_storage_margin", "projected_storage_margin"},
    {"projected_downlink_margin", "projected_downlink_margin"},
    {"projected_power_margin", "projected_power_margin"}
  ]
  @branch_comparison_resource_projection_maximum_fields [
    {"projected_storage_overflow_mb", "projected_storage_overflow_mb"},
    {"projected_downlink_shortfall_mb", "projected_downlink_shortfall_mb"},
    {"projected_battery_overuse_wh", "projected_battery_overuse_wh"},
    {"storage_limited_downlinked_mb", "storage_limited_downlinked_mb"},
    {"unused_downlink_capacity_mb", "unused_downlink_capacity_mb"}
  ]
  @branch_comparison_resource_projection_peak_fields [
    {"resource_projection_peak_storage_overflow_mb", "storage_overflow_mb"},
    {"resource_projection_peak_downlink_shortfall_mb", "downlink_shortfall_mb"},
    {"resource_projection_peak_battery_overuse_wh", "battery_overuse_wh"},
    {"resource_projection_peak_unused_downlink_capacity_mb", "unused_downlink_capacity_mb"}
  ]
  @branch_comparison_first_resource_pressure_fields [
    {"first_resource_pressure_activity_id", "activity_id"},
    {"first_resource_pressure_activity_type", "activity_type"},
    {"first_resource_pressure_starts_at_s", "starts_at_s"},
    {"first_resource_pressure_direction", "direction"},
    {"first_resource_pressure_ground_station_id", "ground_station_id"},
    {"first_resource_pressure_station_calendar_entry_id", "station_calendar_entry_id"},
    {"first_resource_pressure_station_calendar_provider_id", "station_calendar_provider_id"},
    {"first_resource_pressure_station_calendar_provider_entry_id",
     "station_calendar_provider_entry_id"},
    {"first_resource_pressure_station_calendar_directions", "station_calendar_directions"}
  ]
  @branch_comparison_resource_projection_availability_pairs [
    {"resource_projection_payload_unavailable_count",
     "resource_projection_payload_unavailable_spacecraft_ids", "payload_unavailable"},
    {"resource_projection_degraded_payload_unavailable_count",
     "resource_projection_degraded_payload_unavailable_spacecraft_ids",
     "spacecraft_degraded_payload_unavailable"},
    {"resource_projection_antenna_unavailable_count",
     "resource_projection_antenna_unavailable_spacecraft_ids", "antenna_unavailable"},
    {"resource_projection_activity_type_suppressed_count",
     "resource_projection_activity_type_suppressed_spacecraft_ids",
     "activity_type_suppressed_by_resource_summary"},
    {"resource_projection_activity_type_incompatible_count",
     "resource_projection_activity_type_incompatible_spacecraft_ids",
     "activity_type_incompatible_with_resource_summary"}
  ]
  @resource_projection_availability_pressure_types ~w(
    spacecraft_unavailable
    payload_unavailable
    spacecraft_degraded_payload_unavailable
    antenna_unavailable
    activity_type_suppressed_by_resource_summary
    activity_type_incompatible_with_resource_summary
  )
  @stable_id_regex ~r/^[A-Za-z0-9][A-Za-z0-9._:@-]*$/

  def validate(issues, artifact) do
    issues
    |> validate_branch_comparison_resource_projection_summary(artifact)
    |> validate_branch_comparison_resource_projection_aggregates(artifact)
    |> validate_branch_comparison_resource_projection_availability(artifact)
    |> validate_branch_comparison_resource_projection_peaks(artifact)
    |> validate_branch_comparison_first_resource_pressure_context(artifact)
  end

  defp validate_branch_comparison_resource_projection_summary(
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
        validate_branch_comparison_resource_projection_summary_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_resource_projection_summary(issues, _artifact), do: issues

  defp validate_branch_comparison_resource_projection_summary_row(
         issues,
         branch,
         row,
         index
       ) do
    case Map.get(branch, "resource_projection_report") do
      %{"projected_resources" => resource_rows} = report
      when is_list(resource_rows) and resource_rows != [] ->
        path = "$.branch_comparison_report.rows[#{index}]"

        issues
        |> validate_optional_copy(
          path <> ".resource_projection_spacecraft_count",
          row,
          "resource_projection_spacecraft_count",
          length(resource_rows),
          "must match the enclosing branch resource projection spacecraft count"
        )
        |> validate_optional_copy(
          path <> ".resource_projection_flow_count",
          row,
          "resource_projection_flow_count",
          resource_projection_flow_count(resource_rows),
          "must match the enclosing branch resource projection flow count"
        )
        |> validate_optional_copy(
          path <> ".resource_projection_warning_count",
          row,
          "resource_projection_warning_count",
          report |> Map.get("warnings", []) |> list_length(),
          "must match the enclosing branch resource projection warning count"
        )
        |> validate_optional_copy(
          path <> ".resource_source_quality_counts",
          row,
          "resource_source_quality_counts",
          Map.get(report, "resource_source_quality_counts"),
          "must match the enclosing branch resource projection source-quality counts"
        )
        |> validate_optional_copy(
          path <> ".resource_trust_boundary_status_counts",
          row,
          "resource_trust_boundary_status_counts",
          Map.get(report, "resource_trust_boundary_status_counts"),
          "must match the enclosing branch resource projection trust-boundary counts"
        )

      _report ->
        issues
    end
  end

  defp resource_projection_flow_count(resource_rows) do
    resource_rows
    |> resource_projection_flow_rows()
    |> length()
  end

  defp resource_projection_flow_rows(resource_rows) do
    resource_rows
    |> Enum.flat_map(fn
      %{"activity_resource_flow" => flows} when is_list(flows) -> flows
      _row -> []
    end)
  end

  defp validate_branch_comparison_resource_projection_aggregates(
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
        validate_branch_comparison_resource_projection_aggregate_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_resource_projection_aggregates(issues, _artifact), do: issues

  defp validate_branch_comparison_resource_projection_aggregate_row(
         issues,
         branch,
         row,
         index
       ) do
    case Map.get(branch, "resource_projection_report") do
      %{"projected_resources" => resource_rows}
      when is_list(resource_rows) and resource_rows != [] ->
        path = "$.branch_comparison_report.rows[#{index}]"

        issues
        |> validate_resource_projection_aggregate_fields(
          path,
          row,
          resource_rows,
          @branch_comparison_resource_projection_minimum_fields,
          &minimum_present/2
        )
        |> validate_resource_projection_aggregate_fields(
          path,
          row,
          resource_rows,
          @branch_comparison_resource_projection_maximum_fields,
          &maximum_present/2
        )
        |> validate_optional_copy(
          path <> ".projected_storage_remaining_mb",
          row,
          "projected_storage_remaining_mb",
          minimum_projected_remaining(
            resource_rows,
            "projected_storage_remaining_mb",
            "storage_capacity_mb",
            "projected_storage_used_mb"
          ),
          "must match the enclosing branch projected storage remaining aggregate"
        )
        |> validate_optional_copy(
          path <> ".projected_downlink_remaining_mb",
          row,
          "projected_downlink_remaining_mb",
          minimum_projected_remaining(
            resource_rows,
            "projected_downlink_remaining_mb",
            "downlink_capacity_mb",
            "estimated_downlink_mb"
          ),
          "must match the enclosing branch projected downlink remaining aggregate"
        )

      _report ->
        issues
    end
  end

  defp validate_resource_projection_aggregate_fields(
         issues,
         path,
         row,
         resource_rows,
         fields,
         aggregate
       ) do
    Enum.reduce(fields, issues, fn {row_field, source_field}, acc ->
      validate_optional_copy(
        acc,
        path <> ".#{row_field}",
        row,
        row_field,
        aggregate.(resource_rows, source_field),
        "must match the enclosing branch resource projection #{source_field} aggregate"
      )
    end)
  end

  defp minimum_present(rows, field) do
    rows
    |> Enum.map(&map_field(&1, field))
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.min(values)
    end
  end

  defp maximum_present(rows, field) do
    rows
    |> Enum.map(&map_field(&1, field))
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.max(values)
    end
  end

  defp minimum_projected_remaining(rows, remaining_field, capacity_field, used_or_demand_field) do
    rows
    |> Enum.flat_map(fn row ->
      remaining = map_field(row, remaining_field)
      capacity = map_field(row, capacity_field)
      used_or_demand = map_field(row, used_or_demand_field)

      cond do
        is_number(remaining) ->
          [remaining]

        is_number(capacity) and is_number(used_or_demand) ->
          [max(capacity - used_or_demand, 0.0)]

        true ->
          []
      end
    end)
    |> case do
      [] -> nil
      values -> Enum.min(values)
    end
  end

  defp validate_branch_comparison_resource_projection_availability(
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
        validate_branch_comparison_resource_projection_availability_row(
          acc,
          branch,
          row,
          index
        )
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_resource_projection_availability(issues, _artifact),
    do: issues

  defp validate_branch_comparison_resource_projection_availability_row(
         issues,
         branch,
         row,
         index
       ) do
    case Map.get(branch, "resource_projection_report") do
      %{"projected_resources" => resource_rows}
      when is_list(resource_rows) and resource_rows != [] ->
        path = "$.branch_comparison_report.rows[#{index}]"
        unavailable_ids = resource_projection_unavailable_spacecraft_ids(resource_rows)

        issues
        |> validate_optional_copy(
          path <> ".resource_projection_unavailable_spacecraft_count",
          row,
          "resource_projection_unavailable_spacecraft_count",
          length(unavailable_ids),
          "must match the enclosing branch unavailable spacecraft count"
        )
        |> validate_optional_copy(
          path <> ".resource_projection_unavailable_spacecraft_ids",
          row,
          "resource_projection_unavailable_spacecraft_ids",
          unavailable_ids,
          "must match the enclosing branch unavailable spacecraft IDs"
        )
        |> validate_resource_projection_availability_pairs(path, row, resource_rows)
        |> validate_optional_copy(
          path <> ".resource_projection_availability_pressure_types",
          row,
          "resource_projection_availability_pressure_types",
          resource_projection_availability_pressure_types(resource_rows),
          "must match the enclosing branch resource availability pressure types"
        )

      _report ->
        issues
    end
  end

  defp validate_resource_projection_availability_pairs(issues, path, row, resource_rows) do
    Enum.reduce(
      @branch_comparison_resource_projection_availability_pairs,
      issues,
      fn {count_field, ids_field, pressure_type}, acc ->
        ids =
          resource_projection_availability_pressure_spacecraft_ids(resource_rows, pressure_type)

        acc
        |> validate_optional_copy(
          path <> ".#{count_field}",
          row,
          count_field,
          length(ids),
          "must match the enclosing branch #{pressure_type} spacecraft count"
        )
        |> validate_optional_copy(
          path <> ".#{ids_field}",
          row,
          ids_field,
          ids,
          "must match the enclosing branch #{pressure_type} spacecraft IDs"
        )
      end
    )
  end

  defp resource_projection_unavailable_spacecraft_ids(resource_rows) do
    resource_rows
    |> Enum.filter(&(map_field(&1, "spacecraft_available") == false))
    |> Enum.map(&map_field(&1, "spacecraft_id"))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp resource_projection_availability_pressure_spacecraft_ids(resource_rows, pressure_type) do
    resource_rows
    |> Enum.filter(fn resource_row ->
      pressure_type in List.wrap(map_field(resource_row, "resource_pressure_types"))
    end)
    |> Enum.map(fn resource_row ->
      map_field(resource_row, "spacecraft_id") || map_field(resource_row, "scenario_id")
    end)
    |> Enum.filter(&stable_id_string?/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp resource_projection_availability_pressure_types(resource_rows) do
    resource_rows
    |> Enum.flat_map(&(map_field(&1, "resource_pressure_types") |> List.wrap()))
    |> Enum.filter(&(&1 in @resource_projection_availability_pressure_types))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp stable_id_string?(value),
    do: is_binary(value) and value != "" and Regex.match?(@stable_id_regex, value)

  defp validate_branch_comparison_resource_projection_peaks(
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
        validate_branch_comparison_resource_projection_peak_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_resource_projection_peaks(issues, _artifact), do: issues

  defp validate_branch_comparison_resource_projection_peak_row(issues, branch, row, index) do
    case Map.get(branch, "resource_projection_report") do
      %{"projected_resources" => resource_rows}
      when is_list(resource_rows) and resource_rows != [] ->
        validate_resource_projection_aggregate_fields(
          issues,
          "$.branch_comparison_report.rows[#{index}]",
          row,
          resource_projection_flow_rows(resource_rows),
          @branch_comparison_resource_projection_peak_fields,
          &maximum_present/2
        )

      _report ->
        issues
    end
  end

  defp validate_branch_comparison_first_resource_pressure_context(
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
        validate_branch_comparison_first_resource_pressure_context_row(
          acc,
          branch,
          row,
          index
        )
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_first_resource_pressure_context(issues, _artifact),
    do: issues

  defp validate_branch_comparison_first_resource_pressure_context_row(
         issues,
         branch,
         row,
         index
       ) do
    case Map.get(branch, "resource_projection_report") do
      %{"projected_resources" => resource_rows}
      when is_list(resource_rows) and resource_rows != [] ->
        path = "$.branch_comparison_report.rows[#{index}]"
        first_pressure = resource_rows |> resource_projection_flow_rows() |> first_pressure()

        issues
        |> validate_first_resource_pressure_fields(path, row, first_pressure)
        |> validate_optional_copy(
          path <> ".first_resource_pressure_kind",
          row,
          "first_resource_pressure_kind",
          resource_pressure_kind(first_pressure),
          "must match the enclosing branch first resource pressure kind"
        )

      _report ->
        issues
    end
  end

  defp validate_first_resource_pressure_fields(issues, path, row, first_pressure) do
    Enum.reduce(
      @branch_comparison_first_resource_pressure_fields,
      issues,
      fn {row_field, source_field}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          map_field(first_pressure, source_field),
          "must match the enclosing branch first resource pressure #{source_field}"
        )
      end
    )
  end

  defp first_pressure(flow_rows) do
    Enum.find(flow_rows, %{}, fn flow_row ->
      positive_number?(map_field(flow_row, "storage_overflow_mb")) or
        positive_number?(map_field(flow_row, "downlink_shortfall_mb")) or
        positive_number?(map_field(flow_row, "battery_overuse_wh")) or
        map_field(flow_row, "resource_effect_reason") in @resource_projection_availability_pressure_types
    end)
  end

  defp resource_pressure_kind(flow_row) do
    cond do
      positive_number?(map_field(flow_row, "storage_overflow_mb")) ->
        "storage_overflow"

      positive_number?(map_field(flow_row, "downlink_shortfall_mb")) ->
        "downlink_shortfall"

      positive_number?(map_field(flow_row, "battery_overuse_wh")) ->
        "battery_depletion"

      map_field(flow_row, "resource_effect_reason") in @resource_projection_availability_pressure_types ->
        map_field(flow_row, "resource_effect_reason")

      true ->
        nil
    end
  end

  defp positive_number?(value), do: is_number(value) and value > 0.0
end
