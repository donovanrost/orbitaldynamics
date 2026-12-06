defmodule Orbital.CampaignEvidence.Families.CandidateDiff.Summary.Report do
  @moduledoc false
  # Values read from one `candidate_diff_report.v1` and its retained, new and
  # invalidated candidate rows: why candidates changed, which candidates and
  # ground stations they name, and the trust boundaries they declare.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1]

  @candidate_lists ["retained_candidates", "new_candidates", "invalidated_candidates"]

  def candidate_count(report, list) when list in @candidate_lists,
    do: length(Map.get(report, list, []))

  def row_count(report) do
    candidate_count(report, "retained_candidates") + candidate_count(report, "new_candidates") +
      candidate_count(report, "invalidated_candidates")
  end

  def rows(report) do
    Map.get(report, "retained_candidates", []) ++
      Map.get(report, "new_candidates", []) ++
      Map.get(report, "invalidated_candidates", [])
  end

  # Counts of a row field's normalized value.
  def value_counts(report, field) do
    report
    |> rows()
    |> Enum.map(&(Map.get(&1, field) |> NormalizedToken.value()))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  # Counts of the values listed under a row field (rows that are not maps list none).
  def list_value_counts(report, field) do
    report
    |> rows()
    |> Enum.flat_map(fn
      %{} = row -> row |> Map.get(field) |> list_value()
      _row -> []
    end)
    |> count_source_report_values()
  end

  def candidate_id(%{} = row) do
    ValueEncoding.stable_id_or_nil(
      Map.get(row, "candidate_id") ||
        Map.get(row, "id") ||
        Map.get(row, "activity_id") ||
        get_in(row, ["activity_context", "activity_id"])
    )
  end

  def candidate_id(_row), do: nil

  def ground_station_id(%{} = row) do
    ValueEncoding.stable_id_or_nil(
      Map.get(row, "ground_station_id") ||
        Map.get(row, "station_id") ||
        nested_station_id(row) ||
        get_in(row, ["source_window", "ground_station_id"]) ||
        get_in(row, ["source_window", "station_id"]) ||
        get_in(row, ["activity_context", "ground_station_id"])
    )
  end

  def ground_station_id(_row), do: nil

  def trust_boundaries(row) do
    row = EncodedValue.stringify_keys(row)

    [
      row["trust_boundary"],
      row["source_trust_boundary"],
      get_in(row, ["provenance", "trust_boundary"]),
      get_in(row, ["source_window", "provenance", "trust_boundary"])
    ]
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

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
