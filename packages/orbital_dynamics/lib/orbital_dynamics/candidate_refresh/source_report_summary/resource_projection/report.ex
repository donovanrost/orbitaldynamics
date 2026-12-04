defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ResourceProjection.Report do
  @moduledoc false
  # Values read from one `resource_projection_report.v1`: its counts, invalid inputs
  # and trust boundaries, and the identities, pressure and direction each projected
  # resource row carries. Rows name the same entity in several places (direct
  # fields, the first pressure, the source activity or contact, nested entities),
  # tried in a fixed order.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      count_source_report_values: 1,
      normalize_trust_boundaries: 1,
      numeric_report_count: 2,
      sorted_string_values: 1
    ]

  # Invalid input kinds: {count field, rows field, explicit ids field, row id fields}.
  @invalid_inputs %{
    activity:
      {"invalid_activity_input_count", "invalid_activity_inputs", "invalid_activity_input_ids",
       ["activity_id", "subject_id", "id"]},
    resource_summary:
      {"invalid_resource_summary_input_count", "invalid_resource_summary_inputs",
       "invalid_resource_summary_input_ids",
       ["resource_summary_id", "subject_id", "spacecraft_id", "id"]}
  }

  @objective_activity_id_fields [
    "source_activity_id",
    "source_activity_ids",
    "selected_activity_ids",
    "selected_contact_ids",
    "satisfied_contact_ids",
    "missed_downlink_activity_id",
    "missed_downlink_activity_ids"
  ]

  @station_id_fields ["ground_station_id", "station_id", "id"]
  @spacecraft_id_fields ["spacecraft_id", "satellite_id", "id"]

  # Entities nested under pressure and source keys, then standalone entity objects.
  @nested_station_sources [
    {"first_resource_pressure", @station_id_fields},
    {"source_activity", @station_id_fields},
    {"source_contact", @station_id_fields}
  ]
  @nested_spacecraft_sources [
    {"first_resource_pressure", ["spacecraft_id", "satellite_id"]},
    {"source_activity", ["spacecraft_id", "satellite_id"]}
  ]
  @entity_station_sources [
    {"ground_station", @station_id_fields},
    {"station", @station_id_fields}
  ]
  @entity_spacecraft_sources [
    {"spacecraft", @spacecraft_id_fields},
    {"satellite", @spacecraft_id_fields}
  ]

  @source_window_paths [
    ["source_window_id"],
    ["source_window_ids"],
    ["source_window", "id"],
    ["first_resource_pressure", "source_window_id"],
    ["source_activity", "source_window_id"],
    ["source_contact", "source_window_id"]
  ]

  @station_calendar_paths %{
    entry: [
      ["station_calendar_entry_id"],
      ["station_calendar_entry_ids"],
      ["station_calendar_entry", "station_calendar_entry_id"],
      ["station_calendar_entry", "id"],
      ["source_station_calendar_entry", "station_calendar_entry_id"],
      ["source_station_calendar_entry", "id"]
    ],
    provider: [
      ["station_calendar_provider_id"],
      ["station_calendar_provider_ids"],
      ["provider_id"],
      ["provider_ids"],
      ["first_resource_pressure_station_calendar_provider_id"],
      ["station_calendar_entry", "station_calendar_provider_id"],
      ["station_calendar_entry", "provider_id"],
      ["source_station_calendar_entry", "station_calendar_provider_id"],
      ["source_station_calendar_entry", "provider_id"]
    ],
    provider_entry: [
      ["station_calendar_provider_entry_id"],
      ["station_calendar_provider_entry_ids"],
      ["provider_entry_id"],
      ["provider_entry_ids"],
      ["station_calendar_entry", "station_calendar_provider_entry_id"],
      ["station_calendar_entry", "provider_entry_id"],
      ["source_station_calendar_entry", "station_calendar_provider_entry_id"],
      ["source_station_calendar_entry", "provider_entry_id"]
    ]
  }

  # Where a row's direction is read from: explicit directions first, then activity types.
  @direction_paths [
    ["first_resource_pressure_direction"],
    ["direction"],
    ["first_resource_pressure", "direction"],
    ["activity_context", "direction"],
    ["source_activity", "direction"],
    ["source_activity", "activity_context", "direction"],
    ["first_resource_pressure_activity_type"],
    ["activity_type"],
    ["first_resource_pressure", "activity_type"],
    ["source_activity", "activity_type"],
    ["type"],
    ["source_activity", "type"]
  ]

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

  ## Counts

  def row_count(report) do
    projected_resource_count(report) + invalid_input_count(report, :activity) +
      invalid_input_count(report, :resource_summary)
  end

  def projected_resource_count(report) do
    case numeric_report_count(report, "projected_resource_count") do
      0 -> report |> projected_rows() |> length()
      count -> count
    end
  end

  def invalid_input_count(report, kind) do
    {count_field, rows_field, _ids_field, _id_fields} = Map.fetch!(@invalid_inputs, kind)

    case numeric_report_count(report, count_field) do
      0 -> length(Map.get(report, rows_field, []))
      count -> count
    end
  end

  # Explicitly listed ids plus the first id field of each invalid input row.
  def invalid_input_ids(report, kind) do
    {_count_field, rows_field, ids_field, id_fields} = Map.fetch!(@invalid_inputs, kind)
    explicit_ids = report |> Map.get(ids_field) |> List.wrap()

    row_ids =
      report
      |> Map.get(rows_field, [])
      |> Enum.map(&EncodedValue.stringify_keys/1)
      |> Enum.map(fn row -> Enum.find_value(id_fields, &Map.get(row, &1)) end)

    sorted_string_values(explicit_ids ++ row_ids)
  end

  ## Trust boundaries

  def trust_boundaries(reports) when is_list(reports) do
    reports
    |> Enum.flat_map(&trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  def trust_boundaries(%{"projected_resources" => rows} = report) when is_list(rows) do
    report
    |> Map.get("projected_resources", [])
    |> Kernel.++(Map.get(report, "invalid_activity_inputs", []))
    |> Kernel.++(Map.get(report, "invalid_resource_summary_inputs", []))
    |> Enum.flat_map(&row_trust_boundaries/1)
    |> Kernel.++([
      Map.get(report, "trust_boundary"),
      get_in(report, ["provenance", "trust_boundary"])
    ])
    |> normalize_trust_boundaries()
  end

  def trust_boundaries(_report), do: []

  defp row_trust_boundaries(row) do
    row = EncodedValue.stringify_keys(row)

    [
      row["resource_trust_boundary"] || row["trust_boundary"] ||
        get_in(row, ["resource_provenance", "trust_boundary"]) ||
        get_in(row, ["provenance", "trust_boundary"]) || row["_source_report_trust_boundary"],
      row["source_trust_boundary"],
      get_in(row, ["source_resource_summary", "trust_boundary"]),
      get_in(row, ["source_resource_summary", "provenance", "trust_boundary"]),
      get_in(row, ["source_resource_projection", "resource_trust_boundary"]),
      get_in(row, ["source_resource_projection", "provenance", "trust_boundary"])
    ]
  end

  ## Projected resource rows

  defp projected_rows(report), do: Map.get(report, "projected_resources", [])

  defp normalized_projected_rows(report),
    do: report |> projected_rows() |> Enum.map(&EncodedValue.stringify_keys/1)

  def pressure_status(row), do: NormalizedToken.value(row["resource_pressure_status"])

  def pressure_types(row) do
    row
    |> Map.get("resource_pressure_types")
    |> List.wrap()
    |> Enum.map(&NormalizedToken.value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
    |> non_empty_list()
  end

  def pressure_status_counts(report) do
    report
    |> projected_rows()
    |> Enum.map(&NormalizedToken.value(Map.get(&1, "resource_pressure_status")))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
  end

  def pressure_type_counts(report) do
    report
    |> normalized_projected_rows()
    |> Enum.flat_map(&(pressure_types(&1) || []))
    |> count_source_report_values()
  end

  def ground_station_counts(report), do: row_value_counts(report, &station_id/1)
  def spacecraft_counts(report), do: row_value_counts(report, &spacecraft_id/1)

  defp row_value_counts(report, value_fun) do
    report |> projected_rows() |> Enum.map(value_fun) |> count_source_report_values()
  end

  def activity_id_counts(report) do
    report
    |> projected_rows()
    |> Enum.flat_map(&(source_activity_ids(&1) || []))
    |> count_source_report_values()
  end

  ## Row identities

  def station_id(row) do
    row = EncodedValue.stringify_keys(row)

    (row["first_resource_pressure_ground_station_id"] || row["ground_station_id"] ||
       row["station_id"] || nested_entity_id(row, @nested_station_sources) ||
       stable_entity_id(row, ["ground_station_id", "station_id"], @entity_station_sources))
    |> ValueEncoding.stable_id_or_nil()
  end

  def spacecraft_id(row) do
    row = EncodedValue.stringify_keys(row)

    (row["spacecraft_id"] || nested_entity_id(row, @nested_spacecraft_sources) ||
       stable_entity_id(row, @spacecraft_id_fields, @entity_spacecraft_sources))
    |> ValueEncoding.stable_id_or_nil()
  end

  def ground_station_ids(row), do: row |> station_id() |> List.wrap() |> sorted_string_values()

  def source_activity_ids(row) do
    row = EncodedValue.stringify_keys(row)

    [
      row["first_resource_pressure_activity_id"],
      row["activity_ids"],
      row["source_activity_ids"],
      [
        nested_entity_id(row, "first_resource_pressure", ["activity_id", "id"]),
        nested_entity_id(row, "source_activity", ["activity_id", "id"])
      ],
      row |> Map.take(@objective_activity_id_fields) |> Map.values()
    ]
    |> List.flatten()
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
    |> non_empty_list()
  end

  def source_window_ids(row), do: path_ids(row, @source_window_paths)

  def station_calendar_entry_ids(row), do: path_ids(row, @station_calendar_paths.entry)
  def station_calendar_provider_ids(row), do: path_ids(row, @station_calendar_paths.provider)

  def station_calendar_provider_entry_ids(row),
    do: path_ids(row, @station_calendar_paths.provider_entry)

  defp path_ids(row, paths) do
    row = EncodedValue.stringify_keys(row)

    paths
    |> Enum.map(&get_in(row, &1))
    |> List.flatten()
    |> sorted_string_values()
  end

  defp stable_entity_id(row, direct_fields, sources) do
    (Enum.find_value(direct_fields, &Map.get(row, &1)) || nested_entity_id(row, sources))
    |> ValueEncoding.stable_id_or_nil()
  end

  defp nested_entity_id(row, sources) when is_map(row) and is_list(sources) do
    Enum.find_value(sources, fn {key, fields} -> nested_entity_id(row, key, fields) end)
  end

  defp nested_entity_id(row, key, fields) when is_map(row) do
    case Map.get(row, key) do
      %{} = entity ->
        entity = EncodedValue.stringify_keys(entity)
        Enum.find_value(fields, &Map.get(entity, &1))

      _entity ->
        nil
    end
  end

  ## Directions

  # Every candidate is normalized before the first usable one is taken.
  defp direction(row) do
    row = EncodedValue.stringify_keys(row)

    @direction_paths
    |> Enum.map(&get_in(row, &1))
    |> Enum.map(&normalize_direction/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp normalize_direction(direction) when direction in [nil, ""], do: nil

  defp normalize_direction(direction) do
    token =
      direction
      |> EncodedValue.value()
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[\s-]+/, "_")

    case Map.fetch(@direction_aliases, token) do
      {:ok, token} -> token
      :error when token in ["nil", ""] -> nil
      :error -> token
    end
  end

  def direction_counts(report) do
    report |> projected_rows() |> Enum.map(&direction/1) |> count_source_report_values()
  end

  def activity_ids_by_direction(report) do
    report
    |> projected_rows()
    |> Enum.flat_map(fn row ->
      direction = direction(row)
      row |> source_activity_ids() |> List.wrap() |> Enum.map(&{direction, &1})
    end)
    |> value_lists_from_pairs()
  end

  ## Pressure routes

  # Ids grouped by each key the rows give them (pressure status, pressure type,
  # station or spacecraft). `:activity` routes keep every id the row lists; `:row`
  # routes skip blank ids. A report whose rows give no pairs falls back to the map it
  # already records under `fallback_field`.
  def route_ids(report, key_fun, ids_fun, ids_mode, fallback_field) do
    report
    |> normalized_projected_rows()
    |> Enum.flat_map(fn row ->
      keys = row |> key_fun.() |> non_blank()
      ids = row |> ids_fun.() |> route_ids_values(ids_mode)
      for key <- keys, id <- ids, do: {key, id}
    end)
    |> Enum.uniq()
    |> case do
      [] -> report |> Map.get(fallback_field) |> value_list_map()
      pairs -> value_lists_from_pairs(pairs)
    end
  end

  defp route_ids_values(ids, :activity), do: List.wrap(ids)
  defp route_ids_values(ids, :row), do: non_blank(ids)

  defp non_blank(values), do: values |> List.wrap() |> Enum.reject(&(&1 in [nil, ""]))

  ## Value list maps

  def value_list_map(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_string_values(List.wrap(values)) do
        [] -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  def value_list_map(_value), do: nil

  defp value_lists_from_pairs(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} ->
      {key, values |> sorted_string_values() |> non_empty_list()}
    end)
    |> non_empty_map()
  end

  def non_empty_map(map) when map_size(map) == 0, do: nil
  def non_empty_map(map), do: map

  defp non_empty_list([]), do: nil
  defp non_empty_list(values), do: values
end
