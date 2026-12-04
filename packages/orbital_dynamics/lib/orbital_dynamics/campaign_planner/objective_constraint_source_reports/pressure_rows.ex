defmodule OrbitalDynamics.CampaignPlanner.ObjectiveConstraintSourceReports.PressureRows do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  def pressure_rows(reports) do
    report_pressure_rows(reports, &Map.get(&1, "rows", []))
  end

  def objective_tradeoff_pressure_rows(reports) do
    report_pressure_rows(reports, &objective_tradeoff_report_rows/1)
  end

  defp report_pressure_rows(reports, rows_fun) do
    reports
    |> Enum.flat_map(fn {report, source_path} ->
      trust_boundary =
        Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

      report
      |> rows_fun.()
      |> Enum.map(&ValueEncoding.stringify_keys/1)
      |> Enum.with_index(1)
      |> Enum.map(fn {row, index} ->
        {Map.put(row, "_source_report_trust_boundary", trust_boundary), source_path, index}
      end)
    end)
  end

  defp objective_tradeoff_report_rows(report) do
    cond do
      is_list(report["tradeoffs"]) -> report["tradeoffs"]
      is_list(report["rows"]) -> report["rows"]
      true -> []
    end
  end
end
