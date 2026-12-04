defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.StationReservation do
  @moduledoc false
  # Summarizes the `station_reservation_report.v1` inputs of a candidate refresh.

  alias __MODULE__.Report

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.StationCalendar.SourceReportFields.ProviderContention.Report,
    as: ProviderContentionReport

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      merge_string_lists: 1,
      normalize_trust_boundaries: 1,
      numeric_report_count: 2,
      report_count: 1,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  # Hold identifiers the reports carry as explicit fields: {summary field, merge, report field}.
  @hold_id_fields [
    {"reservation_hold_ids", :strings, "reservation_hold_ids"},
    {"reservation_hold_ids_by_expiration_status", :ids,
     "reservation_hold_ids_by_expiration_status"},
    {"reservation_hold_ids_by_status", :ids, "reservation_hold_ids_by_status"},
    {"reservation_hold_ids_by_reserved_by", :ids, "reservation_hold_ids_by_reserved_by"},
    {"reservation_hold_ids_by_row_type", :ids, "reservation_hold_ids_by_row_type"},
    {"reservation_hold_contact_ids_by_expiration_status", :ids,
     "reservation_hold_contact_ids_by_expiration_status"},
    {"reservation_hold_review_contact_ids", :strings, "review_contact_ids"}
  ]

  @provider_contention_maps [
    {"provider_calendar_contention_provider_counts", &ProviderContentionReport.provider_counts/1,
     :counts},
    {"provider_calendar_contention_ground_station_counts",
     &ProviderContentionReport.ground_station_counts/1, :counts},
    {"provider_calendar_contention_provider_entry_ids_by_provider",
     &ProviderContentionReport.provider_entry_ids_by_provider/1, :ids},
    {"provider_calendar_contention_provider_entry_ids_by_ground_station",
     &ProviderContentionReport.provider_entry_ids_by_ground_station/1, :ids},
    {"provider_calendar_contention_provider_entry_ids_by_direction",
     &ProviderContentionReport.provider_entry_ids_by_direction/1, :ids}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    hold = hold_fields(reports)

    source_fields(sources, reports)
    |> Map.merge(provider_contention_fields(reports))
    |> Map.merge(reservation_fields(reports))
    |> Map.merge(direction_fields(reports, hold))
    |> Map.merge(hold)
    |> compact_map()
  end

  defp hold_fields(reports) do
    counts = %{
      "reservation_review_count" => sum_report_count(reports, &Report.review_count/1),
      "reservation_hold_count" => optional_count_sum(reports, "reservation_hold_count"),
      "affected_contact_reservation_hold_count" =>
        optional_count_sum(reports, "affected_contact_reservation_hold_count"),
      "provider_calendar_contention_hold_count" =>
        optional_count_sum(reports, "provider_calendar_contention_hold_count"),
      "reservation_hold_review_status_counts" =>
        count_report_field_values(reports, "reservation_hold_review_status"),
      "reservation_hold_status_counts" =>
        merge_report_values(reports, &Map.get(&1, "reservation_hold_status_counts"), :counts)
    }

    expiration = %{
      "reservation_hold_expiration_count" =>
        optional_count_sum(reports, "reservation_hold_expiration_count"),
      "earliest_reservation_hold_expires_at_s" =>
        reports
        |> Enum.map(&(Map.get(&1, "earliest_reservation_hold_expires_at_s") |> numeric_value()))
        |> Enum.reject(&is_nil/1)
        |> Enum.min(fn -> nil end),
      "reservation_hold_expiration_status_counts" =>
        merge_report_values(
          reports,
          &Map.get(&1, "reservation_hold_expiration_status_counts"),
          :counts
        )
    }

    ids =
      Map.new(@hold_id_fields, fn {key, kind, field} ->
        {key, merge_report_values(reports, &Map.get(&1, field), kind)}
      end)

    directions = %{
      "reservation_hold_ids_by_direction" =>
        merge_report_values(reports, &Report.hold_ids_by_direction/1, :ids),
      "reservation_hold_contact_ids_by_direction" =>
        merge_report_values(reports, &Report.hold_contact_ids_by_direction/1, :ids)
    }

    import_readiness = %{
      "reservation_hold_import_readiness_status_counts" =>
        merge_report_values(reports, &Report.import_readiness_status_counts/1, :counts),
      "reservation_hold_import_classification_counts" =>
        merge_report_values(reports, &Report.import_classification_counts/1, :counts),
      "reservation_hold_ready_for_import_count" =>
        optional_count_sum(reports, "ready_for_import_count"),
      "reservation_hold_review_required_before_import_count" =>
        optional_count_sum(reports, "review_required_before_import_count"),
      "reservation_hold_no_import_required_count" =>
        optional_count_sum(reports, "no_import_required_count"),
      "reservation_hold_import_status_counts" =>
        hold_import_values(reports, "reservation_hold_import_status_counts", :counts),
      "required_import_action_counts" =>
        hold_import_values(reports, "required_import_action_counts", :counts)
    }

    import_ids =
      Map.new(
        ~w(reservation_hold_ids_by_import_status reservation_hold_ids_by_required_import_action reservation_hold_contact_ids_by_import_status),
        &{&1, hold_import_values(reports, &1, :ids)}
      )

    counts
    |> Map.merge(expiration)
    |> Map.merge(ids)
    |> Map.merge(directions)
    |> Map.merge(import_readiness)
    |> Map.merge(import_ids)
  end

  defp source_fields(sources, reports) do
    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "station_reservation_report.v1",
      "count" => length(sources),
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "source_summary_model_counts" => count_report_field_values(reports, "source_summary_model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(reports, "source_summary_schema_contract"),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type"),
      "trust_boundary_status" => trust_boundary_status(reports),
      "trust_boundaries" => trust_boundaries(reports)
    }
  end

  defp provider_contention_fields(reports) do
    base = %{
      "provider_calendar_contention_group_count" =>
        sum_report_count(reports, &Report.provider_calendar_contention_group_count/1),
      "provider_calendar_contention_group_ids" => ProviderContentionReport.group_ids(reports),
      "provider_calendar_contention_source_entry_ids" =>
        ProviderContentionReport.source_entry_ids(reports),
      "provider_calendar_contention_provider_entry_ids" =>
        ProviderContentionReport.provider_entry_ids(reports)
    }

    Map.merge(
      base,
      Map.new(@provider_contention_maps, fn {key, value_fun, kind} ->
        {key, merge_report_values(reports, value_fun, kind)}
      end)
    )
  end

  defp reservation_fields(reports) do
    counts = %{
      "affected_contact_count" => sum_report_count(reports, &Report.affected_contact_count/1),
      "station_reservation_evidence_row_count" =>
        sum_report_count(reports, &Report.evidence_count/1),
      "station_reservation_expiration_evidence_row_count" =>
        sum_report_count(reports, &Report.expiration_evidence_count/1)
    }

    expires_at_s = Report.expires_at_s(reports)

    statuses = %{
      "reservation_expires_at_s" => expires_at_s,
      "earliest_reservation_expires_at_s" =>
        expires_at_s |> List.wrap() |> Enum.min(fn -> nil end),
      "station_reservation_match_status_counts" =>
        merge_report_values(reports, &Report.match_status_counts/1, :counts),
      "reservation_status_counts" =>
        merge_report_values(reports, &Report.status_counts/1, :counts)
    }

    ids = %{
      "affected_contact_ids" => Report.affected_contact_ids(reports),
      "contact_ids_by_match_status" =>
        merge_report_values(reports, &Report.contact_ids_by_match_status/1, :ids),
      "contact_ids_by_status" =>
        merge_report_values(reports, &Report.contact_ids_by_status/1, :ids),
      "reservation_ids" => Report.ids(reports),
      "reservation_ids_by_match_status" =>
        merge_report_values(reports, &Report.ids_by_match_status/1, :ids),
      "reservation_ids_by_status" => merge_report_values(reports, &Report.ids_by_status/1, :ids),
      "reserved_by_counts" => merge_report_values(reports, &Report.reserved_by_counts/1, :counts),
      "contact_ids_by_reserved_by" =>
        merge_report_values(reports, &Report.contact_ids_by_reserved_by/1, :ids),
      "reservation_ids_by_reserved_by" =>
        merge_report_values(reports, &Report.ids_by_reserved_by/1, :ids)
    }

    counts |> Map.merge(statuses) |> Map.merge(ids)
  end

  defp direction_fields(reports, hold) do
    direction_counts = merge_report_values(reports, &Report.direction_counts/1, :counts)

    contact_ids_by_direction =
      merge_report_values(reports, &Report.contact_ids_by_direction/1, :ids)

    %{
      "direction_counts" => direction_counts,
      "contact_ids_by_direction" => contact_ids_by_direction,
      "direction_routing" =>
        direction_routing(
          direction_counts,
          contact_ids_by_direction,
          Map.get(hold, "reservation_hold_ids_by_direction", %{}),
          Map.get(hold, "reservation_hold_contact_ids_by_direction", %{})
        )
    }
  end

  # Routes per direction: the contacts reserved for it and the reservation holds
  # (and their contacts) recorded against it.
  defp direction_routing(direction_counts, contact_ids, hold_ids, hold_contact_ids) do
    direction_counts = if is_map(direction_counts), do: direction_counts, else: %{}

    id_maps = [
      {"contact_ids", value_list_map(contact_ids) || %{}},
      {"reservation_hold_ids", value_list_map(hold_ids) || %{}},
      {"reservation_hold_contact_ids", value_list_map(hold_contact_ids) || %{}}
    ]

    [direction_counts | Enum.map(id_maps, &elem(&1, 1))]
    |> Enum.map(&Map.keys/1)
    |> List.flatten()
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn direction ->
      route =
        Map.new(id_maps, fn {field, ids_by_direction} ->
          {field, Map.get(ids_by_direction, direction, [])}
        end)
        |> Map.put("contact_count", Map.get(direction_counts, direction))
        |> compact_map()

      {direction, route}
    end)
    |> non_empty_map()
  end

  defp value_list_map(%{} = value_map) do
    value_map
    |> Enum.map(fn {key, values} ->
      {EncodedValue.value(key),
       values
       |> List.wrap()
       |> Enum.map(&EncodedValue.value/1)
       |> Enum.reject(&(&1 in [nil, ""]))
       |> Enum.uniq()
       |> Enum.sort()}
    end)
    |> Map.new()
    |> non_empty_map()
  end

  defp value_list_map(_value), do: nil

  defp hold_import_values(reports, field, kind),
    do: merge_report_values(reports, &Report.hold_import_value(&1, field), kind)

  defp merge_report_values(reports, value_fun, :counts),
    do: reports |> Enum.map(value_fun) |> merge_count_maps()

  defp merge_report_values(reports, value_fun, :ids),
    do: reports |> Enum.map(value_fun) |> merge_string_list_maps()

  defp merge_report_values(reports, value_fun, :strings),
    do: reports |> Enum.map(value_fun) |> merge_string_lists()

  defp optional_count_sum(reports, field) do
    if Enum.any?(reports, &Map.has_key?(&1, field)) do
      reports
      |> Enum.map(&numeric_report_count(&1, field))
      |> Enum.sum()
      |> report_count()
    end
  end

  defp trust_boundary_status(reports) do
    case trust_boundaries(reports) do
      [] -> "missing"
      _trust_boundaries -> "declared"
    end
  end

  defp trust_boundaries(reports) do
    reports
    |> Enum.flat_map(&report_trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  defp report_trust_boundaries(%{} = report) do
    rows =
      Map.get(report, "affected_contacts", []) ++
        Map.get(report, "provider_calendar_contention_groups", [])

    rows
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.map(fn row ->
      row["trust_boundary"] || row["station_calendar_trust_boundary"] ||
        get_in(row, ["provenance", "trust_boundary"]) ||
        get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"])
    end)
    |> Kernel.++(source_report_trust_boundaries([report]))
  end

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
