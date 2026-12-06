defmodule Orbital.CampaignEvidence.Families.ProviderCounteroffer.Summary.Report do
  @moduledoc false
  # Reads values out of one `provider_counteroffer_report.v2` input: its declared counts,
  # or else what its counteroffer rows say.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NumericValue
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2, sorted_string_values: 1]

  # The first of these that holds any row maps holds the report's rows.
  @row_fields ~w(rows import_readiness_rows plan_impact_rows review_rows)

  @timing_delta_fields ~w(
    provider_counteroffer_start_delta_s
    provider_counteroffer_end_delta_s
    provider_counteroffer_duration_delta_s
  )

  def rows(report) do
    Enum.find_value(@row_fields, [], fn field ->
      report
      |> Map.get(field, [])
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> case do
        [] -> nil
        rows -> rows
      end
    end)
  end

  ## Counts declared by the report, or else counted from its rows

  def row_count(report),
    do: declared_count(report, "counteroffer_count", &(&1 |> rows() |> length()))

  def reviewable_count(report) do
    declared_count(report, "reviewable_count", fn report ->
      report |> rows() |> Enum.count(& &1["reviewable"])
    end)
  end

  def cost_delta_count(report) do
    declared_count(report, "counteroffer_cost_delta_count", fn report ->
      report |> rows() |> Enum.count(&is_number(Map.get(&1, "provider_counteroffer_cost_delta")))
    end)
  end

  def cost_delta_total(report) do
    case NumericValue.value(Map.get(report, "counteroffer_cost_delta_total")) do
      total when total in [nil, 0, 0.0] ->
        report
        |> rows()
        |> Enum.map(&Map.get(&1, "provider_counteroffer_cost_delta"))
        |> Enum.filter(&is_number/1)
        |> Enum.sum()

      total ->
        total
    end
  end

  def timing_shift_count(report) do
    declared_count(report, "timing_shift_counteroffer_count", fn report ->
      report |> rows() |> Enum.count(&timing_shift?/1)
    end)
  end

  def lock_deadline_count(report) do
    declared_count(report, "counteroffer_lock_deadline_count", fn report ->
      report
      |> rows()
      |> Enum.count(&is_number(Map.get(&1, "provider_counteroffer_lock_deadline_s")))
    end)
  end

  defp declared_count(report, field, row_count) do
    case numeric_report_count(report, field) do
      count when count in [0, 0.0] -> row_count.(report)
      count -> count
    end
  end

  ## Row values

  def timing_delta_count(report, field),
    do: report |> rows() |> Enum.count(&is_number(row_numeric_value(&1, field)))

  def lock_deadline_values(report) do
    [
      NumericValue.value(Map.get(report, "earliest_counteroffer_lock_deadline_s"))
      | report
        |> rows()
        |> Enum.map(&row_numeric_value(&1, "provider_counteroffer_lock_deadline_s"))
    ]
  end

  defp timing_shift?(row) do
    Enum.any?(@timing_delta_fields, fn field ->
      case row_numeric_value(row, field) do
        nil -> false
        value -> value != 0.0
      end
    end)
  end

  defp row_numeric_value(row, field), do: row |> Map.get(field) |> NumericValue.value()

  # Counts of a row token, or the report's own count map when it has no rows.
  def counts_by_field(report, counts_field, row_field) do
    case encoded_rows(report) do
      [] ->
        Map.get(report, counts_field)

      rows ->
        rows
        |> Enum.map(&(Map.get(&1, row_field) |> NormalizedToken.value()))
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.frequencies()
        |> non_empty_map()
    end
  end

  # Counteroffer ids by a row token.
  def ids_by_field(report, row_field) do
    report
    |> encoded_rows()
    |> Enum.flat_map(fn row ->
      status = NormalizedToken.value(Map.get(row, row_field))
      counteroffer_id = ValueEncoding.stable_id_or_nil(Map.get(row, "provider_counteroffer_id"))

      if status in [nil, ""] or counteroffer_id in [nil, ""],
        do: [],
        else: [{status, counteroffer_id}]
    end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_string_values(values)} end)
    |> non_empty_map()
  end

  defp encoded_rows(report), do: report |> rows() |> Enum.map(&EncodedValue.stringify_keys/1)

  def trust_boundaries(report) do
    report
    |> Map.get("rows", [])
    |> Enum.flat_map(fn row ->
      row = EncodedValue.stringify_keys(row)

      [
        row["trust_boundary"],
        get_in(row, ["provenance", "trust_boundary"]),
        get_in(row, ["source_station_calendar_entry", "trust_boundary"]),
        get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"])
      ]
    end)
  end

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
