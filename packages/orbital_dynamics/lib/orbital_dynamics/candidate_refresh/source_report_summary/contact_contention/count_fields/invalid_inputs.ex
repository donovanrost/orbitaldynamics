defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention.CountFields.InvalidInputs do
  @moduledoc false
  # Reads the invalid contact inputs of a contact contention report.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2, sorted_string_values: 1]

  # The declared count, or else the number of invalid input rows.
  def count(report) do
    case numeric_report_count(report, "invalid_contact_input_count") do
      0 -> report |> rows() |> length()
      count -> count
    end
  end

  # The declared ids together with the ids of the invalid input rows.
  def ids(report) do
    explicit_ids = report |> Map.get("invalid_contact_input_ids") |> List.wrap()

    row_ids =
      report
      |> rows()
      |> Enum.map(&EncodedValue.stringify_keys/1)
      |> Enum.map(
        &ValueEncoding.stable_id_or_nil(&1["contact_id"] || &1["id"] || &1["subject_id"])
      )

    sorted_string_values(explicit_ids ++ row_ids)
  end

  # The ids, when there are exactly as many as the invalid input count.
  def correlated_ids(count, ids) when is_number(count) and count > 0 and is_list(ids) do
    ids = sorted_string_values(ids)
    if length(ids) == count, do: ids
  end

  def correlated_ids(_count, _ids), do: nil

  def required_operator_action_counts(report) do
    report
    |> rows()
    |> Enum.map(&NormalizedToken.value(Map.get(&1, "required_operator_action")))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  defp rows(report), do: Map.get(report, "invalid_contact_inputs", [])
end
