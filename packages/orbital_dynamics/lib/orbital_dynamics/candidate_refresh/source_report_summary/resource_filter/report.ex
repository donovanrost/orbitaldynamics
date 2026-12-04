defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ResourceFilter.Report do
  @moduledoc false
  # Values read from one `resource_filter_report.v1`: its counts, invalid inputs and
  # trust boundaries, and the suppressed candidates grouped by reason, spacecraft,
  # resource, blocking dimension and direction. A suppressed candidate row also
  # stands for the source contacts it carries; reports whose rows give no pairs fall
  # back to the grouped maps they already record.

  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.ObjectiveSatisfaction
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

  @candidate_id_paths [
    ["id"],
    ["candidate_id"],
    ["activity_id"],
    ["source_candidate_id"],
    ["source_activity_id"],
    ["activity_context", "id"],
    ["activity_context", "activity_id"],
    ["source_activity_context", "id"],
    ["source_activity_context", "activity_id"],
    ["source_contact_candidate", "id"],
    ["source_contact_candidate", "candidate_id"],
    ["source_contact_candidate", "activity_id"],
    ["contact_candidate", "id"],
    ["contact_candidate", "candidate_id"],
    ["contact_candidate", "activity_id"]
  ]

  @source_contact_fields [
    "source_contact_candidate",
    "source_contact_candidates",
    "source_candidate",
    "contact_candidate",
    "source_contact",
    "source_contacts",
    "contact"
  ]

  @resource_id_fields [
    "resource_id",
    "resource_summary_id",
    "resource_name",
    "battery_id",
    "storage_resource_id",
    "energy_resource_id",
    "resource"
  ]

  # Where a candidate's direction is read from, in order.
  @direction_paths [
    ["direction"],
    ["type"],
    ["activity_type"],
    ["activity_context", "direction"],
    ["activity_context", "type"],
    ["activity_context", "activity_type"],
    ["source_activity_context", "direction"],
    ["source_activity_context", "type"],
    ["source_activity_context", "activity_type"],
    ["source_contact_candidate", "direction"],
    ["source_contact_candidate", "type"],
    ["source_contact_candidate", "activity_type"],
    ["contact_candidate", "direction"],
    ["contact_candidate", "type"],
    ["contact_candidate", "activity_type"]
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

  ## Report fields

  def contract(report),
    do: Map.get(report, "source_summary_schema_contract") || Map.get(report, "schema_contract")

  def row_count(report),
    do: suppressed_candidate_count(report) + invalid_resource_summary_input_count(report)

  def suppressed_candidate_count(report) do
    case numeric_report_count(report, "suppressed_candidate_count") do
      0 -> length(Map.get(report, "suppressed_candidates", []))
      count -> count
    end
  end

  def invalid_resource_summary_input_count(report) do
    case numeric_report_count(report, "invalid_resource_summary_input_count") do
      0 -> length(Map.get(report, "invalid_resource_summary_inputs", []))
      count -> count
    end
  end

  def invalid_resource_summary_input_ids(report) do
    explicit_ids = report |> Map.get("invalid_resource_summary_input_ids") |> List.wrap()

    row_ids =
      report
      |> Map.get("invalid_resource_summary_inputs", [])
      |> Enum.map(&EncodedValue.stringify_keys/1)
      |> Enum.map(&(&1["resource_summary_id"] || &1["subject_id"]))

    sorted_string_values(explicit_ids ++ row_ids)
  end

  ## Trust boundaries

  def trust_boundaries(reports) when is_list(reports) do
    reports
    |> Enum.flat_map(&report_trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  def trust_boundaries(%{} = report), do: report_trust_boundaries(report)
  def trust_boundaries(_report), do: []

  defp report_trust_boundaries(%{"suppressed_candidates" => rows} = report) when is_list(rows) do
    report
    |> Map.get("suppressed_candidates", [])
    |> Kernel.++(Map.get(report, "invalid_resource_summary_inputs", []))
    |> Enum.flat_map(fn row ->
      row = EncodedValue.stringify_keys(row)

      [
        row["resource_trust_boundary"],
        row["trust_boundary"],
        get_in(row, ["source_resource_summary", "trust_boundary"]),
        get_in(row, ["source_resource_summary", "provenance", "trust_boundary"]),
        get_in(row, ["resource_provenance", "trust_boundary"]),
        get_in(row, ["provenance", "trust_boundary"])
      ]
    end)
    |> Kernel.++([
      Map.get(report, "trust_boundary"),
      get_in(report, ["provenance", "trust_boundary"])
    ])
    |> normalize_trust_boundaries()
  end

  defp report_trust_boundaries(_report), do: []

  ## Suppressed candidates

  def suppressed_reason_counts(report), do: field_counts(report, "suppressed_reason") || %{}
  def blocking_dimension_counts(report), do: field_counts(report, "resource_blocking_dimension")
  def spacecraft_counts(report), do: value_counts(report, &spacecraft_id/1)
  def resource_counts(report), do: value_counts(report, &resource_id/1)

  def candidate_ids_by_suppressed_reason(report) do
    candidate_ids(report, &suppressed_reason/1, [
      "candidate_ids_by_suppressed_reason",
      "suppressed_candidate_ids_by_reason"
    ])
  end

  def candidate_ids_by_spacecraft(report) do
    candidate_ids(report, &spacecraft_id/1, [
      "candidate_ids_by_spacecraft",
      "suppressed_candidate_ids_by_spacecraft_id"
    ])
  end

  def candidate_ids_by_resource(report),
    do: candidate_ids(report, &resource_id/1, ["candidate_ids_by_resource"])

  def candidate_ids_by_blocking_dimension(report) do
    candidate_ids(report, &blocking_dimension/1, [
      "candidate_ids_by_blocking_dimension",
      "suppressed_candidate_ids_by_resource_blocking_dimension"
    ])
  end

  defp rows(report) do
    report
    |> Map.get("suppressed_candidates", [])
    |> Enum.map(&EncodedValue.stringify_keys/1)
  end

  defp suppressed_reason(row), do: normalized_field(row, "suppressed_reason")
  defp blocking_dimension(row), do: normalized_field(row, "resource_blocking_dimension")
  defp normalized_field(row, field), do: row |> Map.get(field) |> NormalizedToken.value()
  defp spacecraft_id(row), do: ObjectiveSatisfaction.spacecraft_id(row)

  defp resource_id(row),
    do: @resource_id_fields |> Enum.find_value(&row[&1]) |> ValueEncoding.stable_id_or_nil()

  defp field_counts(report, field) do
    report
    |> rows()
    |> Enum.map(&normalized_field(&1, field))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> non_empty_map()
  end

  defp value_counts(report, value_fun),
    do: report |> rows() |> Enum.map(value_fun) |> count_source_report_values()

  # Candidate ids keyed by `key_fun`, or the first grouped map the report records
  # under `recorded_fields` when its rows give none.
  defp candidate_ids(report, key_fun, recorded_fields) do
    case report |> rows() |> candidate_pairs(key_fun) do
      [] -> recorded_fields |> Enum.find_value(&Map.get(report, &1)) |> value_list_map()
      pairs -> ids_from_pairs(pairs)
    end
  end

  # {key, candidate id} for each row and each source contact it carries; a contact
  # without its own key or id takes the row's.
  defp candidate_pairs(rows, key_fun) do
    Enum.flat_map(rows, fn row ->
      row_key = key_fun.(row)
      row_candidate_id = candidate_id(row)

      row
      |> source_contacts()
      |> Kernel.++([row])
      |> Enum.map(fn candidate ->
        {key_fun.(candidate) || row_key, candidate_id(candidate) || row_candidate_id}
      end)
      |> Enum.reject(fn {key, id} -> key in [nil, ""] or id in [nil, ""] end)
      |> Enum.uniq()
    end)
  end

  defp candidate_id(row) do
    @candidate_id_paths
    |> Enum.map(&get_in(row, &1))
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp source_contacts(row) do
    @source_contact_fields
    |> Enum.map(&row[&1])
    |> Enum.flat_map(&List.wrap/1)
    |> List.flatten()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&EncodedValue.stringify_keys/1)
  end

  ## Directions

  def direction_counts(report) do
    case direction_pairs(report) do
      [] -> report |> Map.get("direction_counts") |> recorded_direction_counts()
      pairs -> pairs |> ids_from_pairs() |> count_ids()
    end
  end

  def candidate_ids_by_direction(report) do
    case direction_pairs(report) do
      [] -> report |> Map.get("candidate_ids_by_direction") |> value_list_map()
      pairs -> ids_from_pairs(pairs)
    end
  end

  defp direction_pairs(report), do: report |> rows() |> candidate_pairs(&direction/1)

  # Every candidate is normalized before the first usable one is taken.
  defp direction(row) do
    @direction_paths
    |> Enum.map(&get_in(row, &1))
    |> Enum.map(&normalize_direction/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp normalize_direction(direction) when direction in [nil, ""], do: nil

  defp normalize_direction(direction) do
    direction
    |> EncodedValue.value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when token in ["nil", ""] -> nil
      token -> Map.get(@direction_aliases, token, token)
    end
  end

  defp recorded_direction_counts(%{} = counts) do
    counts
    |> Enum.reduce(%{}, fn {direction, count}, acc ->
      case {normalize_direction(direction), ValueEncoding.numeric_value(count)} do
        {nil, _count} -> acc
        {_direction, nil} -> acc
        {direction, count} -> Map.update(acc, direction, trunc(count), &(&1 + trunc(count)))
      end
    end)
    |> non_empty_map()
  end

  defp recorded_direction_counts(_counts), do: nil

  defp count_ids(nil), do: nil
  defp count_ids(ids_by_key), do: Map.new(ids_by_key, fn {key, ids} -> {key, length(ids)} end)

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

  defp ids_from_pairs(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_strings(values)} end)
    |> non_empty_map()
  end

  defp sorted_strings(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  def non_empty_map(map) when map_size(map) == 0, do: nil
  def non_empty_map(map), do: map
end
