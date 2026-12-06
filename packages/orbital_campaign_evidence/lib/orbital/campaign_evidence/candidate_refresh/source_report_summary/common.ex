defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common do
  @moduledoc false
  # Helpers the report readers share. How the values of several reports are merged is
  # `Orbital.Lineage.Aggregate`; the merge functions here only keep the old names.

  alias __MODULE__.EncodedValue
  alias __MODULE__.NormalizedToken
  alias __MODULE__.NumericValue
  alias __MODULE__.StationReservationEvidence
  alias Orbital.Lineage.Aggregate

  defdelegate merge_count_maps(count_maps), to: Aggregate, as: :count_maps
  defdelegate merge_numeric_maps(numeric_maps), to: Aggregate, as: :numeric_maps
  defdelegate merge_string_lists(lists), to: Aggregate, as: :strings
  defdelegate merge_string_list_maps(list_maps), to: Aggregate, as: :string_lists
  defdelegate merge_numeric_list_maps(list_maps), to: Aggregate, as: :numeric_lists

  def merge_nested_numeric_maps(numeric_maps),
    do: Aggregate.merge(:nested_numeric_maps, numeric_maps)

  def merge_nested_string_list_maps(list_maps),
    do: Aggregate.merge(:nested_string_lists, list_maps)

  defdelegate report_count(value), to: Aggregate, as: :count

  def sum_report_count(reports, counter),
    do: reports |> Enum.map(counter) |> Enum.map(&report_count/1) |> Enum.sum()

  def sum_report_numeric_values(reports, counter),
    do: Aggregate.merge(:sum_number, Enum.map(reports, counter))

  def numeric_report_count(report, field), do: NumericValue.value(Map.get(report, field)) || 0

  def count_values(values) do
    values
    |> Enum.map(&EncodedValue.value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
  end

  def count_source_report_values(values) do
    values
    |> Enum.map(&NormalizedToken.value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> non_empty_map()
  end

  def count_report_field_values(reports, field),
    do: reports |> Enum.map(&Map.get(&1, field)) |> count_source_report_values()

  def sorted_string_values(values) when is_list(values) do
    values
    |> Enum.map(&EncodedValue.value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def sorted_string_values(_values), do: []

  def source_field_values(%{} = source, field) do
    case Map.get(source, field) do
      values when is_list(values) -> values
      value when value in [nil, ""] -> []
      value -> [value]
    end
  end

  def source_field_values(_source, _field), do: []

  def source_rows(report, field \\ "rows"),
    do: report |> Map.get(field, []) |> Enum.map(&EncodedValue.stringify_keys/1)

  def compact_map(map) when is_map(map),
    do: map |> Enum.reject(fn {_key, value} -> is_nil(value) end) |> Map.new()

  defdelegate report_station_reservation_evidence_count(report),
    to: StationReservationEvidence,
    as: :evidence_count

  defdelegate report_station_reservation_expiration_evidence_count(report),
    to: StationReservationEvidence,
    as: :expiration_evidence_count

  def source_report_trust_boundaries(reports) do
    reports
    |> Enum.flat_map(fn report ->
      [
        Map.get(report, "trust_boundary"),
        get_in(report, ["provenance", "trust_boundary"]),
        get_in(report, ["metadata", "trust_boundary"])
        | List.wrap(Map.get(report, "trust_boundaries"))
      ]
    end)
    |> normalize_trust_boundaries()
  end

  def source_report_trust_boundary_status(reports) do
    case source_report_trust_boundaries(reports) do
      [] -> "missing"
      _trust_boundaries -> "declared"
    end
  end

  def normalize_trust_boundaries(values) do
    values
    |> Enum.map(&EncodedValue.value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
