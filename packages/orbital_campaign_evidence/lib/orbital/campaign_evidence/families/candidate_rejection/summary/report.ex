defmodule Orbital.CampaignEvidence.Families.CandidateRejection.Summary.Report do
  @moduledoc false
  # Values read from one `candidate_rejection_report.v2` and its rows: why
  # candidates were rejected, the operator actions they require, which candidates
  # and ground stations they name and the trust boundaries they declare. Explicit
  # report fields are used when the report has no rows.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1, numeric_report_count: 2]

  def row_count(report) do
    case numeric_report_count(report, "row_count") do
      0 -> length(Map.get(report, "rows", []))
      count -> count
    end
  end

  # A row's rejection reasons, else its primary rejection reason.
  def rejection_reason_counts(report) do
    case rows(report) do
      [] ->
        Map.get(report, "rejection_reason_counts")

      rows ->
        rows
        |> Enum.flat_map(fn row ->
          case list_value(Map.get(row, "rejection_reasons")) do
            [] -> List.wrap(Map.get(row, "primary_rejection_reason"))
            reasons -> reasons
          end
        end)
        |> count_source_report_values()
    end
  end

  def required_action_counts(report) do
    case rows(report) do
      [] ->
        Map.get(report, "required_operator_action_counts")

      rows ->
        rows
        |> Enum.map(&(&1 |> Map.get("required_operator_action") |> NormalizedToken.value()))
        |> frequencies()
    end
  end

  def candidate_id_counts(report) do
    report
    |> rows()
    |> Enum.map(&(&1 |> Map.get("candidate_id") |> ValueEncoding.stable_id_or_nil()))
    |> frequencies()
  end

  def ground_station_counts(report) do
    report
    |> rows()
    |> Enum.map(fn
      %{} = row ->
        Enum.find_value(
          [
            Map.get(row, "ground_station_id"),
            get_in(row, ["activity_context", "ground_station_id"])
          ],
          &ValueEncoding.stable_id_or_nil/1
        )

      _row ->
        nil
    end)
    |> frequencies()
  end

  def trust_boundaries(report) do
    report
    |> Map.get("rows", [])
    |> Enum.flat_map(fn row ->
      row = EncodedValue.stringify_keys(row)

      [
        row["trust_boundary"],
        row["source_trust_boundary"],
        get_in(row, ["provenance", "trust_boundary"]),
        get_in(row, ["activity_context", "provenance", "trust_boundary"])
      ]
    end)
  end

  defp rows(report), do: report |> Map.get("rows", []) |> Enum.map(&EncodedValue.stringify_keys/1)

  defp frequencies(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when map_size(counts) == 0 -> nil
      counts -> counts
    end
  end

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
