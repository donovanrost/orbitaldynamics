defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.LinkCapacity.Report do
  @moduledoc false
  # Values read from one link capacity input: a `link_capacity_report.v1` report or a
  # `link_capacity_summary.v1` / `relay_data_path_summary.v1` summary. Values come from
  # the report's rows (the report itself when it has none) and fall back to the
  # report's own fields; a link capacity summary is read from its fields.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [merge_count_maps: 1, merge_string_list_maps: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Counts
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding
  alias OrbitalDynamics.Communications.LinkCapacity, as: CommunicationsLinkCapacity

  @link_capacity_summary "link_capacity_summary.v1"
  @relay_data_path_summary "relay_data_path_summary.v1"

  @identifiers ~w(contact_ids source_window_ids station_calendar_entry_ids station_calendar_provider_entry_ids)

  # Where an identifier is read from a row or source contact: singular keys, list keys
  # (rows, and source contacts in direction routing), keys only rows carry, and nested
  # paths.
  @identifier_paths %{
    "source_window_ids" =>
      {~w(source_window_id), ~w(source_window_ids), [],
       [~w(source_window id), ~w(activity_context source_window_id)]},
    "station_calendar_entry_ids" =>
      {~w(station_calendar_entry_id), ~w(station_calendar_entry_ids),
       ~w(source_station_calendar_entry_id),
       [
         ~w(station_calendar_entry station_calendar_entry_id),
         ~w(station_calendar_entry id),
         ~w(source_station_calendar_entry station_calendar_entry_id),
         ~w(source_station_calendar_entry id)
       ]},
    "station_calendar_provider_entry_ids" =>
      {~w(station_calendar_provider_entry_id provider_entry_id),
       ~w(station_calendar_provider_entry_ids provider_entry_ids), [],
       [
         ~w(station_calendar_entry station_calendar_provider_entry_id),
         ~w(station_calendar_entry provider_entry_id),
         ~w(source_station_calendar_entry station_calendar_provider_entry_id),
         ~w(source_station_calendar_entry provider_entry_id)
       ]}
  }

  # Row fields that name the contacts a row was routed through.
  @source_contact_fields ~w(
    selected_contact_ids selected_contact_id actual_throughput_contact_ids
    actual_throughput_contact_id actual_completion_contact_ids actual_completion_contact_id
    required_downlink_contact_ids required_downlink_contact_id contact_ids contact_id
    selected_contacts selected_contact actual_throughput_contacts actual_throughput_contact
    actual_completion_contacts actual_completion_contact required_downlink_contacts
    required_downlink_contact source_contacts source_contact contacts contact
  )

  # A link capacity summary carries these grouped ids by ground station id.
  @summary_grouped_ids %{
    {"ground_station", "contact_ids"} => "contact_ids_by_ground_station_id",
    {"ground_station", "station_calendar_entry_ids"} =>
      "station_calendar_entry_ids_by_ground_station_id"
  }

  # Counted rows: {summary field counted for a link capacity summary, row value tested}.
  @counted_rows %{
    "selected_shortfall_row_count" =>
      {"shortfall_ground_station_ids", "selected_downlink_shortfall_mb"},
    "actual_shortfall_row_count" =>
      {"actual_shortfall_ground_station_ids", "actual_downlink_shortfall_mb"},
    "actual_throughput_row_count" => {"actual_throughput_contact_ids", "actual_throughput_mb"},
    "capacity_adjusted_throughput_row_count" =>
      {"capacity_adjusted_throughput_mb_by_ground_station_id", "capacity_adjusted_throughput_mb"}
  }

  # Relay id lists: {explicit report field, row fields}.
  @relay_ids %{
    "relay_route_ids" => {"route_ids", ~w(route_id)},
    "source_spacecraft_ids" => {"source_spacecraft_ids", ~w(source_spacecraft_id)},
    "relay_spacecraft_ids" =>
      {"relay_spacecraft_ids", ~w(relay_chain_spacecraft_ids relay_spacecraft_id)},
    "ground_downlink_contact_ids" =>
      {"ground_downlink_contact_ids", ~w(ground_downlink_contact_id)}
  }

  @direction_aliases %{
    "cmd" => "command",
    "commanding" => "command",
    "commands" => "command",
    "sband_command" => "command",
    "s_band_command" => "command",
    "uplink" => "uplink",
    "up" => "uplink",
    "up_link" => "uplink",
    "dl" => "downlink",
    "down" => "downlink",
    "downlinking" => "downlink",
    "downlink" => "downlink",
    "down_link" => "downlink",
    "tracking" => "tracking",
    "track" => "tracking",
    "track_ing" => "tracking",
    "tracking_pass" => "tracking",
    "health" => "health_check",
    "health_check" => "health_check",
    "healthcheck" => "health_check",
    "health_check_window" => "health_check",
    "contact" => "contact"
  }

  def identifiers, do: @identifiers

  @doc "Expands a link capacity or relay data path summary that carries rows into a report."
  def normalize(%{} = summary) do
    summary = EncodedValue.stringify_keys(summary)

    rows =
      summary
      |> Map.get("rows", [])
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&EncodedValue.stringify_keys/1)

    cond do
      contract?(summary, @link_capacity_summary) and rows != [] ->
        %{
          "schema_contract" => "link_capacity_report.v1",
          "rows" => rows,
          "source" => summary["source"]
        }
        |> CommunicationsLinkCapacity.summary()
        |> Map.put("rows", rows)
        |> Map.merge(summary_metadata(summary))

      contract?(summary, @relay_data_path_summary) and rows != [] ->
        rows
        |> CommunicationsLinkCapacity.relay_data_path_summary(source: summary["source"])
        |> Map.merge(summary_metadata(summary))

      true ->
        summary
    end
  end

  def normalize(report), do: report

  # Throughput

  def row_count(report, "row_count") do
    cond do
      contract?(report, @link_capacity_summary) -> summary_integer(report, "station_count")
      contract?(report, @relay_data_path_summary) -> summary_integer(report, "route_count")
      is_list(Map.get(report, "rows")) -> length(Map.get(report, "rows"))
      true -> 1
    end
  end

  def row_count(report, field) do
    {summary_field, row_field} = Map.fetch!(@counted_rows, field)

    if contract?(report, @link_capacity_summary) do
      summary_count(report, summary_field)
    else
      report |> rows() |> Enum.count(&counted_row?(row_field, Map.get(&1, row_field)))
    end
  end

  def numeric_total(report, field) do
    report
    |> rows()
    |> Enum.map(&numeric_value(Map.get(&1, field)))
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  def numeric_values_by_ground_station(report, field) do
    if contract?(report, @link_capacity_summary) do
      report |> Map.get("#{field}_by_ground_station_id") |> numeric_map()
    else
      numeric_values_by(report, field, &station_id/1)
    end
  end

  def numeric_values_by_direction(report, field),
    do: numeric_values_by(report, field, &row_direction/1)

  def ground_station_counts(report) do
    if contract?(report, @link_capacity_summary) do
      report |> Map.get("ground_station_ids") |> Counts.normalized_values()
    else
      row_key_counts(report, "ground_station_id", &station_id/1)
    end
  end

  def spacecraft_counts(report) do
    row_key_counts(report, "spacecraft_id", &spacecraft_id(&1, :counts)) ||
      explicit_count_map(report, "spacecraft_counts")
  end

  @doc "Ids of the selected or actual throughput (`kind`) contacts, or of their lineage."
  def lineage_ids(report, kind, "contact_ids") do
    field = "#{kind}_contact_ids"

    if contract?(report, @link_capacity_summary) do
      explicit_ids(report, field)
    else
      report |> rows() |> Enum.flat_map(&lineage_contact_ids(&1, kind)) |> sorted_values() ||
        explicit_ids(report, field)
    end
  end

  def lineage_ids(report, kind, identifier) do
    report
    |> rows()
    |> Enum.flat_map(&(contact_lineage_ids(&1, contact_fields(kind), identifier) || []))
    |> sorted_values() || explicit_ids(report, "#{kind}_#{identifier}")
  end

  def lineage_contact_id_counts(report, kind) do
    if contract?(report, @link_capacity_summary) do
      report |> Map.get("#{kind}_contact_ids") |> List.wrap() |> Counts.normalized_values()
    else
      report
      |> rows()
      |> Enum.flat_map(&lineage_contact_ids(&1, kind))
      |> Counts.normalized_values()
    end
  end

  # Routing

  @doc "`identifier` values grouped by direction, ground station, spacecraft or requirement status."
  def grouped_ids(report, grouping, identifier) do
    summary_field = @summary_grouped_ids[{grouping, identifier}]

    if summary_field && contract?(report, @link_capacity_summary) do
      explicit_id_map(report, summary_field)
    else
      report |> rows() |> Enum.flat_map(&pairs(&1, grouping, identifier)) |> grouped_values() ||
        explicit_id_map(report, "#{identifier}_by_#{grouping}")
    end
  end

  def direction_counts(report) do
    report
    |> rows()
    |> Enum.flat_map(&pairs(&1, "direction", "contact_ids"))
    |> grouped_values()
    |> id_counts()
  end

  def requirement_status_counts(report) do
    rows = rows(report)

    merge_count_maps([
      Counts.normalized_rows(rows, "downlink_requirement_status"),
      Counts.normalized_rows(rows, "actual_downlink_requirement_status")
    ])
  end

  # Relay

  def route_count(report, field) do
    if contract?(report, @relay_data_path_summary) do
      summary_integer(report, field)
    else
      report
      |> rows()
      |> Enum.count(fn row ->
        case numeric_value(Map.get(row, "relay_hop_count")) do
          hop_count when is_number(hop_count) -> counted_route?(field, hop_count)
          _hop_count -> false
        end
      end)
    end
  end

  def relay_ids(report, field) do
    {explicit_field, row_fields} = Map.fetch!(@relay_ids, field)
    explicit_relay_ids(report, explicit_field) || relay_row_ids(report, row_fields)
  end

  def relay_status_counts(report, status_field) do
    explicit_count_map(report, "#{status_field}_counts") ||
      report |> rows() |> Counts.normalized_rows(status_field)
  end

  def relay_route_ids_by(report, field) do
    explicit_id_map(report, "route_ids_by_#{field}") || relay_route_ids_by_row(report, field)
  end

  # {key, id} pairs of one row for `grouping`.

  defp pairs(row, "direction", "contact_ids") do
    row = stringify_keys(row)
    row_direction = row_direction(row)

    row
    |> source_contact_values()
    |> Enum.map(&{contact_direction(&1) || row_direction, source_contact_id(&1)})
    |> unique_pairs()
  end

  # A source contact's ids take its own direction, the row's ids the row's.
  defp pairs(row, "direction", identifier) do
    row = stringify_keys(row)
    row_direction = row_direction(row)

    contact_pairs =
      row
      |> source_contact_maps()
      |> Enum.flat_map(fn contact ->
        direction = contact_direction(contact) || row_direction

        contact
        |> contact_ids(identifier, :direction_contact)
        |> Enum.map(&{direction, &1})
      end)

    row_ids =
      case identifier do
        "source_window_ids" -> own_ids(row, identifier)
        _identifier -> row_ids(row, identifier, :direction_contact)
      end

    row_pairs = row_ids |> List.wrap() |> Enum.map(&{row_direction, &1})
    unique_pairs(contact_pairs ++ row_pairs)
  end

  defp pairs(row, "requirement_status", identifier) do
    row = stringify_keys(row)

    [
      {row["downlink_requirement_status"], status_ids(row, "selected", identifier)},
      {row["actual_downlink_requirement_status"],
       status_ids(row, "actual_throughput", identifier)}
    ]
    |> Enum.flat_map(fn {status, ids} ->
      status = ValueEncoding.normalized_token(status)
      ids |> List.wrap() |> Enum.map(&{status, &1})
    end)
    |> unique_pairs()
  end

  defp pairs(row, grouping, identifier) when grouping in ["ground_station", "spacecraft"] do
    row = stringify_keys(row)

    key =
      case grouping do
        "ground_station" -> station_id(row)
        "spacecraft" -> spacecraft_id(row, :routing)
      end

    ids =
      case identifier do
        "contact_ids" -> source_contact_ids(row)
        _identifier -> row_ids(row, identifier, :contact)
      end

    ids |> List.wrap() |> Enum.map(&{key, &1}) |> unique_pairs()
  end

  defp status_ids(row, kind, "contact_ids"), do: lineage_contact_ids(row, kind)

  defp status_ids(row, kind, "source_window_ids") do
    contact_lineage_ids(row, contact_objects(kind), "source_window_ids") ||
      own_ids(row, "source_window_ids")
  end

  defp status_ids(row, kind, identifier) do
    contact_lineage_ids(row, contact_objects(kind), identifier) ||
      row_ids(row, identifier, :contact)
  end

  defp unique_pairs(pairs) do
    pairs
    |> Enum.reject(fn {key, id} -> key in [nil, ""] or id in [nil, ""] end)
    |> Enum.uniq()
  end

  # Row values

  defp rows(%{"rows" => rows}) when is_list(rows), do: Enum.map(rows, &stringify_keys/1)
  defp rows(%{} = report), do: [stringify_keys(report)]

  defp station_id(row) do
    [row["ground_station_id"], row["station_id"], nested_station_id(row)]
    |> Enum.find_value(&stable_id_or_nil/1)
  end

  defp nested_station_id(row) do
    Enum.find_value(["ground_station", "station"], fn station_key ->
      case Map.get(row, station_key) do
        %{} = station ->
          Enum.find_value(["ground_station_id", "station_id", "id"], &Map.get(station, &1))

        _station ->
          nil
      end
    end)
  end

  # Throughput counts read list values of a source contact's spacecraft fields;
  # routing reads only single values there.
  defp spacecraft_id(row, use) do
    [
      row["spacecraft_id"],
      row["source_spacecraft_id"],
      row["scenario_id"],
      row
      |> source_contact_maps()
      |> Enum.flat_map(fn contact ->
        [
          contact["spacecraft_id"],
          contact["scenario_id"],
          get_in(contact, ["spacecraft", "id"]),
          get_in(contact, ["satellite", "id"])
        ]
      end)
      |> then(fn values ->
        if use == :routing, do: Enum.map(values, &stable_id_or_nil/1), else: values
      end)
    ]
    |> List.flatten()
    |> Enum.find_value(&stable_id_or_nil/1)
  end

  # Reads a row and its source contacts alike.
  defp row_direction(row) do
    [
      row["direction"],
      get_in(row, ["activity_context", "direction"]),
      row["type"],
      row["activity_type"],
      get_in(row, ["activity_context", "type"]),
      get_in(row, ["activity_context", "activity_type"])
    ]
    |> Enum.map(&normalize_direction/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp contact_direction(%{} = contact), do: contact |> stringify_keys() |> row_direction()
  defp contact_direction(_contact), do: nil

  defp counted_row?("capacity_adjusted_throughput_mb", value), do: numeric_value(value) != nil
  defp counted_row?(_row_field, value), do: is_number(value) and value > 0.0

  defp counted_route?("relay_route_count", hop_count), do: hop_count > 0
  defp counted_route?("direct_downlink_route_count", hop_count), do: hop_count == 0

  defp numeric_values_by(report, field, key_fun) do
    report
    |> rows()
    |> Enum.reduce(%{}, fn row, totals ->
      key = key_fun.(row)
      value = row |> Map.get(field) |> numeric_value()

      if key in [nil, ""] or is_nil(value) do
        totals
      else
        Map.update(totals, key, value, &(&1 + value))
      end
    end)
    |> non_empty_map()
  end

  defp row_key_counts(report, key, key_fun) do
    report
    |> rows()
    |> Enum.map(&Map.put(&1, key, key_fun.(&1)))
    |> Counts.normalized_rows(key)
  end

  # Source contacts

  defp source_contact_values(row) do
    @source_contact_fields
    |> Enum.map(&row[&1])
    |> List.flatten()
  end

  defp source_contact_maps(row) do
    row
    |> source_contact_values()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&stringify_keys/1)
  end

  defp source_contact_id(%{} = contact) do
    contact = stringify_keys(contact)

    [
      contact["id"],
      contact["activity_id"],
      contact["contact_id"],
      get_in(contact, ["activity_context", "id"]),
      get_in(contact, ["activity_context", "activity_id"])
    ]
    |> Enum.find_value(&stable_id_or_nil/1)
  end

  defp source_contact_id(value), do: stable_id_or_nil(value)

  defp source_contact_ids(row) do
    row
    |> source_contact_values()
    |> Enum.map(&source_contact_id/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
    |> non_empty_list()
  end

  defp contact_fields(kind),
    do: ["#{kind}_contact_ids", "#{kind}_contact_id", "#{kind}_contacts", "#{kind}_contact"]

  defp contact_objects(kind), do: ["#{kind}_contacts", "#{kind}_contact"]

  # Ids of the contacts a row lists in `kind` contact fields.
  defp lineage_contact_ids(row, kind) do
    kind
    |> contact_fields()
    |> Enum.flat_map(&List.wrap(Map.get(row, &1)))
    |> List.flatten()
    |> Enum.map(&source_contact_id/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  # `identifier` values of the contacts a row lists in `fields`.
  defp contact_lineage_ids(row, fields, identifier) do
    fields
    |> Enum.flat_map(&List.wrap(Map.get(row, &1)))
    |> List.flatten()
    |> Enum.flat_map(&contact_ids(&1, identifier, :contact))
    |> sorted_values()
  end

  # Identifier values

  defp identifier_paths(identifier, kind) do
    {singular, lists, row_only, nested} = Map.fetch!(@identifier_paths, identifier)

    case kind do
      :contact -> singular ++ nested
      :direction_contact -> singular ++ lists ++ nested
      :row -> singular ++ lists ++ row_only ++ nested
    end
  end

  defp path_ids(map, paths) do
    paths
    |> Enum.map(fn
      key when is_binary(key) -> map[key]
      path -> get_in(map, path)
    end)
    |> List.flatten()
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  defp contact_ids(%{} = contact, identifier, kind),
    do: contact |> stringify_keys() |> path_ids(identifier_paths(identifier, kind))

  defp contact_ids(_contact, _identifier, _kind), do: []

  # Ids the row names itself.
  defp own_ids(row, identifier) do
    row |> path_ids(identifier_paths(identifier, :row)) |> Enum.uniq() |> Enum.sort()
  end

  # Ids the row and its source contacts name.
  defp row_ids(row, identifier, contact_kind) do
    own_ids = path_ids(row, identifier_paths(identifier, :row))

    contact_ids =
      row
      |> source_contact_maps()
      |> Enum.flat_map(&contact_ids(&1, identifier, contact_kind))

    (own_ids ++ contact_ids) |> Enum.uniq() |> Enum.sort() |> non_empty_list()
  end

  # Relay values

  defp explicit_relay_ids(report, field) do
    report
    |> stringify_keys()
    |> Map.get(field)
    |> List.wrap()
    |> List.flatten()
    |> sorted_values()
  end

  defp relay_row_ids(report, fields) do
    report
    |> rows()
    |> Enum.flat_map(fn row ->
      fields
      |> Enum.flat_map(&List.wrap(Map.get(row, &1)))
      |> List.flatten()
    end)
    |> List.flatten()
    |> sorted_values()
  end

  defp relay_route_ids_by_row(report, field) do
    report
    |> rows()
    |> Enum.flat_map(fn row ->
      status = ValueEncoding.normalized_token(Map.get(row, field))
      row |> Map.get("route_id") |> List.wrap() |> Enum.map(&{status, &1})
    end)
    |> Enum.reject(fn {status, id} -> status in [nil, ""] or id in [nil, ""] end)
    |> Enum.reduce(%{}, fn {status, id}, acc ->
      Map.update(
        acc,
        status,
        [to_string(id)],
        &([to_string(id) | &1] |> Enum.uniq() |> Enum.sort())
      )
    end)
    |> non_empty_map()
  end

  # Report fields

  defp contract?(%{} = report, contract) do
    Map.get(report, "schema_contract") == contract or
      Map.get(report, "source_summary_schema_contract") == contract
  end

  defp contract?(_report, _contract), do: false

  defp summary_metadata(summary) do
    Map.take(summary, [
      "provenance",
      "source",
      "source_summary_model",
      "source_summary_schema_contract",
      "source_artifact_type"
    ])
  end

  defp summary_count(report, field) do
    case Map.get(report, field) do
      values when is_list(values) -> length(values)
      %{} = values -> map_size(values)
      value -> integer_value(value)
    end
  end

  defp summary_integer(report, field), do: integer_value(Map.get(report, field))

  defp integer_value(value) when is_integer(value), do: value
  defp integer_value(value) when is_float(value), do: trunc(value)

  defp integer_value(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _parse -> 0
    end
  end

  defp integer_value(_value), do: 0

  defp explicit_ids(report, field) do
    report |> stringify_keys() |> Map.get(field) |> List.wrap() |> sorted_values()
  end

  defp explicit_id_map(report, field) do
    case report |> stringify_keys() |> Map.get(field) do
      %{} = value -> merge_string_list_maps([value])
      _value -> nil
    end
  end

  defp explicit_count_map(report, field) do
    case report |> stringify_keys() |> Map.get(field) do
      %{} = value -> value
      _value -> nil
    end
  end

  defp numeric_map(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, value}, acc ->
      case numeric_value(value) do
        value when is_number(value) -> Map.put(acc, to_string(key), value)
        _value -> acc
      end
    end)
    |> non_empty_map()
  end

  defp numeric_map(_value), do: nil

  # Value maps

  defp grouped_values(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_values(values)} end)
    |> non_empty_map()
  end

  defp id_counts(nil), do: nil
  defp id_counts(ids_by_key), do: Map.new(ids_by_key, fn {key, ids} -> {key, length(ids)} end)

  defp sorted_values(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> non_empty_list()
  end

  defp non_empty_list([]), do: nil
  defp non_empty_list(values), do: values

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  # Normalization

  defp stringify_keys(value), do: ValueEncoding.stringify_keys(value)
  defp stable_id_or_nil(value), do: ValueEncoding.stable_id_or_nil(value)
  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp normalize_direction(direction) when direction in [nil, ""], do: nil

  defp normalize_direction(direction) do
    direction
    |> ValueEncoding.encode_value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when is_map_key(@direction_aliases, token) -> Map.fetch!(@direction_aliases, token)
      "nil" -> nil
      "" -> nil
      value -> value
    end
  end
end
