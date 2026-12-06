defmodule Orbital.CampaignEvidence.Families.ValidationSafetyCase.Summary.Report do
  @moduledoc false
  # Values read from one `validation_safety_case_summary.v2` and its evidence rows:
  # evidence statuses, input contracts and refs, and the per-field counts the rows
  # carry. Summaries without evidence rows fall back to their own aggregate fields.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      numeric_report_count: 2,
      sum_report_count: 2
    ]

  # Aggregate fields an evidence count can be recovered from, in order of preference.
  @evidence_count_fields [
    "evidence_status_counts",
    "evidence_refs_by_status",
    "evidence_refs_by_contract",
    "input_contract_counts"
  ]

  def evidence_count(report) do
    case evidence(report) do
      [] -> aggregate_evidence_count(report)
      rows -> length(rows)
    end
  end

  def evidence_status_count(report, status, fallback_field) do
    case evidence(report) do
      [] -> aggregate_status_count(report, status, fallback_field)
      rows -> Enum.count(rows, &(status(&1) == status))
    end
  end

  def evidence_field_count(report, field) do
    case evidence(report) do
      [] -> integer(report, field)
      rows -> sum_report_count(rows, &numeric_report_count(&1, field))
    end
  end

  def evidence_status_counts(report) do
    case evidence(report) do
      [] -> Map.get(report, "evidence_status_counts")
      rows -> rows |> Enum.map(&status/1) |> count_source_report_values()
    end
  end

  def input_contract_counts(report) do
    case evidence(report) do
      [] ->
        case Map.get(report, "input_contract_counts") do
          %{} = counts ->
            counts

          _counts ->
            report |> Map.get("input_contracts") |> list_value() |> count_source_report_values()
        end

      rows ->
        rows |> Enum.map(&contract/1) |> count_source_report_values()
    end
  end

  # Evidence refs grouped by the rows' status or schema contract, else the
  # summary's own `evidence_refs_by_status` or `evidence_refs_by_contract`.
  def refs_by(report, field) do
    case evidence(report) do
      [] ->
        Map.get(report, refs_by_field(field))

      rows ->
        rows
        |> Enum.reduce(%{}, fn row, refs_by_value ->
          value = if field == "schema_contract", do: contract(row), else: Map.get(row, field)
          ref = Map.get(row, "evidence_ref") || Map.get(row, "ref")

          if value in [nil, ""] or ref in [nil, ""] do
            refs_by_value
          else
            Map.update(refs_by_value, to_string(value), [to_string(ref)], &[to_string(ref) | &1])
          end
        end)
        |> Map.new(fn {value, refs} -> {value, refs |> Enum.uniq() |> Enum.sort()} end)
        |> compact_map()
    end
  end

  defp evidence(report),
    do: report |> Map.get("evidence", []) |> Enum.map(&EncodedValue.stringify_keys/1)

  defp status(row), do: Map.get(row, "status") || Map.get(row, "evidence_status")
  defp contract(row), do: Map.get(row, "schema_contract") || Map.get(row, "input_contract")

  defp refs_by_field("schema_contract"), do: "evidence_refs_by_contract"
  defp refs_by_field(field), do: "evidence_refs_by_#{field}"

  defp aggregate_evidence_count(report) do
    Enum.find_value(@evidence_count_fields, :error, fn field ->
      case Map.get(report, field) do
        %{} = map -> {:ok, aggregate_count(field, map)}
        _map -> false
      end
    end)
    |> case do
      {:ok, count} -> count
      :error -> integer(report, "evidence_count")
    end
  end

  defp aggregate_count(field, counts)
       when field in ["evidence_status_counts", "input_contract_counts"] do
    counts |> Map.values() |> Enum.map(&integer_value/1) |> Enum.sum()
  end

  defp aggregate_count(_field, refs_by_key) do
    refs_by_key
    |> Enum.flat_map(fn {_key, refs} -> list_value(refs) end)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> length()
  end

  defp aggregate_status_count(report, status, fallback_field) do
    cond do
      is_map(Map.get(report, "evidence_status_counts")) ->
        report |> Map.get("evidence_status_counts") |> integer(status)

      is_map(Map.get(report, "evidence_refs_by_status")) ->
        report
        |> Map.get("evidence_refs_by_status")
        |> Map.get(status, [])
        |> list_value()
        |> length()

      true ->
        integer(report, fallback_field)
    end
  end

  defp integer(%{} = summary, field), do: summary |> Map.get(field) |> integer_value()

  defp integer_value(value) when is_integer(value), do: value
  defp integer_value(value) when is_float(value), do: trunc(value)

  defp integer_value(value) when is_binary(value) do
    case Integer.parse(value) do
      {count, ""} -> count
      _error -> 0
    end
  end

  defp integer_value(_value), do: 0

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
