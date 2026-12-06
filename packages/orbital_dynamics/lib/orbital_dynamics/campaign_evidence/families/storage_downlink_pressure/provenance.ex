defmodule OrbitalDynamics.CampaignEvidence.Families.StorageDownlinkPressure.Provenance do
  @moduledoc """
  The provenance stage of the storage and downlink pressure family: a view over the summaries of
  contact allocation, link capacity and resource projection together, so it declares its own
  `replay_fun` and `fields_fun` (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding
  alias OrbitalDynamics.CampaignEvidence.Families.Provenance

  @families ~w(contact_allocation_report link_capacity_report resource_projection_report)

  # contact_allocation_report fields copied with a `%{}` default
  @allocation_map_fields ~w(
    capacity_pack_status_counts capacity_pack_contact_status_counts
    capacity_pack_required_capacity_fraction_by_ground_station
    capacity_pack_required_capacity_fraction_by_status
    capacity_pack_required_capacity_fraction_by_direction
    capacity_pack_selected_required_capacity_fraction_by_ground_station
    capacity_pack_deferred_required_capacity_fraction_by_ground_station
    capacity_pack_selected_required_capacity_fraction_by_direction
    capacity_pack_deferred_required_capacity_fraction_by_direction
    capacity_pack_contact_ids_by_ground_station capacity_pack_contact_ids_by_direction
    capacity_pack_contact_ids_by_status capacity_pack_selected_contact_ids_by_ground_station
    capacity_pack_deferred_contact_ids_by_ground_station
    capacity_pack_selected_contact_ids_by_direction capacity_pack_deferred_contact_ids_by_direction
    required_capacity_fraction_source_counts required_capacity_fraction_contact_ids_by_source
  )

  # contact_allocation_report fields copied as-is (nil when absent)
  @allocation_optional_fields ~w(
    reduced_capacity_packed_contact_ids reduced_capacity_deferred_contact_ids
    reduced_capacity_pack_status_counts capacity_pack_group_ids capacity_pack_group_ids_by_status
  )

  @allocation_fraction_fields ~w(
    capacity_pack_required_capacity_fraction capacity_pack_selected_required_capacity_fraction
    capacity_pack_deferred_required_capacity_fraction
  )

  # {replay field, contact_allocation_report field}, copied with a `%{}` default
  @allocation_renamed_fields [
    {"contact_allocation_status_counts", "allocation_status_counts"},
    {"contact_allocation_reason_counts", "allocation_reason_counts"}
  ]

  @capacity_pack_contact_id_fields ~w(
    capacity_pack_contact_ids_by_ground_station_id capacity_pack_contact_ids_by_ground_station
    capacity_pack_contact_ids_by_direction capacity_pack_contact_ids_by_status
    capacity_pack_selected_contact_ids_by_ground_station_id
    capacity_pack_selected_contact_ids_by_ground_station
    capacity_pack_selected_contact_ids_by_direction
    capacity_pack_deferred_contact_ids_by_ground_station_id
    capacity_pack_deferred_contact_ids_by_ground_station
    capacity_pack_deferred_contact_ids_by_direction
    required_capacity_fraction_contact_ids_by_source
  )

  @throughput_map_fields ~w(
    capacity_adjusted_throughput_mb_by_ground_station
    selected_capacity_adjusted_throughput_mb_by_ground_station
    unused_capacity_adjusted_throughput_mb_by_ground_station
    capacity_adjusted_throughput_mb_by_direction
    selected_capacity_adjusted_throughput_mb_by_direction
    unused_capacity_adjusted_throughput_mb_by_direction
  )

  @actual_throughput_list_fields ~w(
    actual_throughput_contact_ids actual_throughput_source_window_ids
    actual_throughput_station_calendar_entry_ids
    actual_throughput_station_calendar_provider_entry_ids
  )

  # link_capacity_report fields copied with a `%{}` default
  @downlink_map_fields ~w(
    downlink_requirement_status_counts direction_counts contact_ids_by_direction
    selected_contact_id_counts
  )

  @link_map_fields @downlink_map_fields ++
                     @throughput_map_fields ++ ["actual_throughput_contact_id_counts"]

  @link_count_fields ~w(
    selected_shortfall_row_count actual_shortfall_row_count actual_throughput_row_count
    capacity_adjusted_throughput_row_count
  )

  @link_total_fields ~w(
    capacity_adjusted_throughput_mb_total selected_capacity_adjusted_throughput_mb_total
    unused_capacity_adjusted_throughput_mb_total
  )

  @shortfall_fields ~w(
    resource_pressure_direction_counts resource_pressure_activity_ids_by_direction
    resource_pressure_ground_station_ids_by_type resource_pressure_source_window_ids_by_type
    resource_pressure_station_calendar_entry_ids_by_type
    resource_pressure_station_calendar_provider_ids_by_type
    resource_pressure_station_calendar_provider_entry_ids_by_type
  )

  # resource_projection_report fields copied with a `%{}` default
  @projection_map_fields ~w(
    resource_projection_spacecraft_counts resource_pressure_activity_id_counts
  ) ++ @shortfall_fields

  # Map-valued fields whose presence signals capacity-pack pressure.
  @capacity_pack_pressure_fields @allocation_map_fields ++
                                   ~w(reduced_capacity_pack_status_counts
                                      capacity_pack_group_ids_by_status)

  @prefix "source_report_storage_downlink_pressure_"
  # Replay summary fields re-exposed as `@prefix <> field`.
  @projected ~w(
    branch_local_storage_downlink_pressure branch_local_storage_pressure
    branch_local_downlink_pressure branch_local_capacity_pack_pressure
    branch_local_downlink_shortfall_pressure branch_local_capacity_adjusted_throughput_pressure
    branch_local_actual_throughput_pressure branch_local_resource_activity_pressure
    capacity_adjusted_throughput_row_count capacity_adjusted_throughput_mb_by_ground_station
    capacity_adjusted_throughput_mb_by_direction
    selected_capacity_adjusted_throughput_mb_by_ground_station
    unused_capacity_adjusted_throughput_mb_by_ground_station
    resource_pressure_station_calendar_provider_ids_by_type
    resource_pressure_station_calendar_provider_entry_ids_by_type
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "storage_downlink_pressure",
      name: "storage_downlink_pressure",
      replay_fun: fn refresh -> refresh |> Provenance.source_reports() |> summary() end,
      fields_fun: fn _refresh, source_reports ->
        summary = summary(source_reports)
        Map.new(@projected, &{@prefix <> &1, Map.get(summary, &1)})
      end
    }
  end

  defp summary(source_reports) do
    reports = Map.take(source_reports, @families)
    allocation = Map.get(reports, "contact_allocation_report", %{})
    link = Map.get(reports, "link_capacity_report", %{})
    projection = Map.get(reports, "resource_projection_report", %{})

    resource_pressure_status_counts =
      Map.get(projection, "resource_pressure_status_counts", %{})

    resource_pressure_type_counts = Map.get(projection, "resource_pressure_type_counts", %{})

    fields =
      %{
        "capacity_pack_contact_count" => capacity_pack_contact_count(allocation),
        "reduced_capacity_pack_group_count" =>
          count_or_nil(allocation, "reduced_capacity_pack_group_count"),
        "ground_station_counts" =>
          merge_count_maps([
            Map.get(allocation, "station_pressure_ground_station_counts", %{}),
            Map.get(link, "ground_station_counts", %{}),
            Map.get(projection, "ground_station_counts", %{})
          ]) || %{},
        "storage_pressure_status_counts" =>
          count_map_matching(resource_pressure_status_counts, "storage"),
        "storage_pressure_type_counts" =>
          count_map_matching(resource_pressure_type_counts, "storage"),
        "downlink_pressure_status_counts" =>
          count_map_matching(resource_pressure_status_counts, "downlink"),
        "downlink_pressure_type_counts" =>
          count_map_matching(resource_pressure_type_counts, "downlink")
      }
      |> Map.merge(Map.new(@allocation_map_fields, &{&1, Map.get(allocation, &1, %{})}))
      |> Map.merge(Map.new(@allocation_optional_fields, &{&1, Map.get(allocation, &1)}))
      |> Map.merge(Map.new(@allocation_fraction_fields, &{&1, numeric_or_zero(allocation, &1)}))
      |> Map.merge(
        Map.new(@allocation_renamed_fields, fn {field, source_field} ->
          {field, Map.get(allocation, source_field, %{})}
        end)
      )
      |> Map.merge(Map.new(@link_map_fields, &{&1, Map.get(link, &1, %{})}))
      |> Map.merge(Map.new(@actual_throughput_list_fields, &{&1, Map.get(link, &1, [])}))
      |> Map.merge(Map.new(@link_count_fields, &{&1, Project.integer(link, &1)}))
      |> Map.merge(Map.new(@link_total_fields, &{&1, numeric_or_zero(link, &1)}))
      |> Map.merge(Map.new(@projection_map_fields, &{&1, Map.get(projection, &1, %{})}))

    %{
      "model" => "artifact_only_candidate_refresh_storage_downlink_pressure_replay_summary",
      "source" => "candidate_refresh.source_report_provenance.storage_downlink_pressure",
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" =>
          "contact_allocation_link_capacity_resource_projection_source_report_provenance_only",
        "operator_authority" => "not_granted_by_storage_downlink_pressure_replay_summary",
        "contact_allocation" => "not_performed_by_summary",
        "resource_projection" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_storage_downlink_pressure_replay_summary",
        "scheduler_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(source_report_fields(reports))
    |> Map.merge(pressure(fields))
    |> Map.merge(fields)
    |> ValueEncoding.compact_nil_values()
  end

  defp pressure(fields) do
    field = &Map.fetch!(fields, &1)
    present? = &present?(field.(&1))

    storage =
      present?.("storage_pressure_status_counts") or present?.("storage_pressure_type_counts")

    resource_activity =
      present?.("resource_pressure_activity_id_counts") or
        present?.("resource_pressure_activity_ids_by_direction")

    downlink_shortfall =
      field.("selected_shortfall_row_count") + field.("actual_shortfall_row_count") > 0 or
        Enum.any?(
          ~w(downlink_pressure_status_counts downlink_pressure_type_counts) ++ @shortfall_fields,
          present?
        )

    capacity_adjusted_throughput =
      field.("capacity_adjusted_throughput_row_count") > 0 or
        field.("capacity_adjusted_throughput_mb_total") +
          field.("selected_capacity_adjusted_throughput_mb_total") +
          field.("unused_capacity_adjusted_throughput_mb_total") > 0.0 or
        Enum.any?(@throughput_map_fields, &(map_size(field.(&1)) > 0))

    actual_throughput =
      field.("actual_throughput_row_count") > 0 or
        map_size(field.("actual_throughput_contact_id_counts")) > 0 or
        Enum.any?(@actual_throughput_list_fields, &(field.(&1) != []))

    capacity_pack =
      (field.("capacity_pack_required_capacity_fraction") || 0.0) +
        (field.("capacity_pack_selected_required_capacity_fraction") || 0.0) +
        (field.("capacity_pack_deferred_required_capacity_fraction") || 0.0) > 0.0 or
        Enum.any?(@capacity_pack_pressure_fields, &(map_size(field.(&1) || %{}) > 0)) or
        (field.("capacity_pack_contact_count") || 0) > 0 or
        (field.("reduced_capacity_packed_contact_ids") || []) != [] or
        (field.("reduced_capacity_deferred_contact_ids") || []) != [] or
        (field.("reduced_capacity_pack_group_count") || 0) > 0 or
        (field.("capacity_pack_group_ids") || []) != []

    downlink =
      downlink_shortfall or Enum.any?(@downlink_map_fields, present?) or
        capacity_adjusted_throughput or actual_throughput or capacity_pack

    %{
      "branch_local_storage_downlink_pressure" => storage or downlink or resource_activity,
      "branch_local_storage_pressure" => storage,
      "branch_local_downlink_pressure" => downlink,
      "branch_local_capacity_pack_pressure" => capacity_pack,
      "branch_local_downlink_shortfall_pressure" => downlink_shortfall,
      "branch_local_capacity_adjusted_throughput_pressure" => capacity_adjusted_throughput,
      "branch_local_actual_throughput_pressure" => actual_throughput,
      "branch_local_resource_activity_pressure" => resource_activity
    }
  end

  defp source_report_fields(reports) do
    %{
      "source_report_count" => reports |> Map.values() |> integer_sum("count"),
      "source_report_row_count" => reports |> Map.values() |> integer_sum("row_count"),
      "source_report_families" => reports |> Map.keys() |> string_values(),
      "source_report_contracts" =>
        reports
        |> Enum.map(fn {_family, summary} -> Map.get(summary, "contract") end)
        |> string_values(),
      "source_report_counts_by_family" => counts_by_family(reports, "count"),
      "source_report_row_counts_by_family" => counts_by_family(reports, "row_count"),
      "source_report_paths" =>
        reports |> Map.values() |> Enum.flat_map(&list_field(&1, "paths")) |> string_values(),
      "source_report_paths_by_family" =>
        reports
        |> Enum.map(fn {family, summary} ->
          {family, string_values(list_field(summary, "paths"))}
        end)
        |> Enum.reject(fn {_family, paths} -> paths == [] end)
        |> Map.new(),
      "source_report_counts_by_trust_boundary_status" =>
        Enum.reduce(reports, %{}, fn {_family, summary}, acc ->
          status = Map.get(summary, "trust_boundary_status")
          count = present_count(summary, "count")

          if is_binary(status) and status != "" and not is_nil(count) do
            Map.update(acc, status, count, &(&1 + count))
          else
            acc
          end
        end),
      "trust_boundaries" =>
        reports
        |> Map.values()
        |> Enum.flat_map(&list_field(&1, "trust_boundaries"))
        |> string_values()
    }
  end

  defp integer_sum(summaries, field),
    do: summaries |> Enum.map(&Project.integer(&1, field)) |> Enum.sum()

  defp counts_by_family(reports, field) do
    reports
    |> Enum.map(fn {family, summary} -> {family, present_count(summary, field)} end)
    |> Enum.reject(fn {_family, count} -> is_nil(count) end)
    |> Map.new()
  end

  defp present_count(summary, field) when is_map(summary) do
    if not is_nil(Map.get(summary, field)), do: Project.integer(summary, field)
  end

  defp present_count(_summary, _field), do: nil

  defp list_field(summary, field), do: summary |> Map.get(field, []) |> List.wrap()

  defp string_values(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  # Unique contact ids across the capacity-pack contact-id maps, or the reported
  # count when the summary carries none of those maps; nil when zero.
  defp capacity_pack_contact_count(summary) do
    count =
      case @capacity_pack_contact_id_fields
           |> Enum.map(&Map.get(summary, &1))
           |> Enum.filter(&is_map/1) do
        [] ->
          ValueEncoding.numeric_value(Map.get(summary, "capacity_pack_contact_count")) || 0

        maps ->
          maps
          |> Enum.flat_map(fn contact_ids_by_group ->
            Enum.flat_map(contact_ids_by_group, fn {_group, contact_ids} ->
              if is_list(contact_ids), do: contact_ids, else: []
            end)
          end)
          |> string_values()
          |> length()
      end

    case count do
      0 -> nil
      count -> count
    end
  end

  defp count_or_nil(summary, field) do
    case Project.integer(summary, field) do
      0 -> nil
      count -> count
    end
  end

  defp count_map_matching(counts, token) when is_map(counts) do
    counts
    |> Enum.filter(fn {key, _value} -> String.contains?(to_string(key), token) end)
    |> Map.new()
  end

  defp count_map_matching(_counts, _token), do: %{}

  defp merge_count_maps(count_maps) do
    count_maps
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn count_map, acc ->
      Enum.reduce(count_map, acc, fn {key, value}, acc ->
        Map.update(acc, key, value, fn
          current when is_integer(current) and is_integer(value) -> current + value
          current -> current
        end)
      end)
    end)
    |> case do
      merged when map_size(merged) == 0 -> nil
      merged -> merged
    end
  end

  defp numeric_or_zero(summary, field),
    do: ValueEncoding.numeric_value(Map.get(summary, field)) || 0.0

  defp present?(value) when is_map(value), do: map_size(value) > 0
  defp present?(value) when is_list(value), do: value != []
  defp present?(nil), do: false
  defp present?(_value), do: true
end
