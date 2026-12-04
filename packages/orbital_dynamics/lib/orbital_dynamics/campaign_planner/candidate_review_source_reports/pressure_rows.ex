defmodule OrbitalDynamics.CampaignPlanner.CandidateReviewSourceReports.PressureRows do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  def candidate_diff_pressure_rows(reports) do
    report_pressure_rows(
      reports,
      &candidate_diff_replacement_rows/1,
      fn source_path -> "#{source_path}.invalidated_candidates" end
    )
  end

  def candidate_rejection_pressure_rows(reports) do
    report_pressure_rows(
      reports,
      fn report ->
        report
        |> Map.get("rows", [])
        |> List.wrap()
      end,
      fn source_path -> "#{source_path}.rows" end
    )
  end

  def candidate_diff_replacement_rows(report) do
    report
    |> Map.get("invalidated_candidates", [])
    |> Enum.map(&ValueEncoding.stringify_keys/1)
    |> Enum.filter(&is_binary(Map.get(&1, "replacement_candidate_id")))
  end

  defp report_pressure_rows(reports, rows_fun, source_path_fun) do
    reports
    |> Enum.flat_map(fn {report, source_path} ->
      trust_boundary =
        Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

      report
      |> rows_fun.()
      |> Enum.map(&ValueEncoding.stringify_keys/1)
      |> Enum.with_index(1)
      |> Enum.map(fn {row, index} ->
        {
          Map.put(row, "_source_report_trust_boundary", trust_boundary),
          source_path_fun.(source_path),
          index
        }
      end)
    end)
  end
end
