defmodule OrbitalDynamics.CampaignPlanner.ModelAcceptanceSourceReports.PressureRows do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  def pressure_rows(reports) do
    reports
    |> Enum.flat_map(fn {report, source_path} ->
      trust_boundary =
        Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

      report
      |> report_pressure_rows()
      |> Enum.with_index(1)
      |> Enum.map(fn {row, index} ->
        row_source =
          row
          |> Map.get("source", "model_acceptance_report")
          |> String.replace_prefix("model_acceptance_report", source_path)

        row =
          row
          |> Map.put("_source_report_trust_boundary", trust_boundary)

        {row, row_source, index}
      end)
    end)
  end

  defp report_pressure_rows(report) do
    report = ValueEncoding.stringify_keys(report || %{})

    report
    |> Map.get("rows", [])
    |> List.wrap()
    |> Enum.map(&ValueEncoding.stringify_keys/1)
    |> Enum.map(fn row ->
      %{
        "source" => "model_acceptance_report.rows",
        "report_id" => report["report_id"],
        "intended_use" => report["intended_use"],
        "model_acceptance_status" => report["status"],
        "model_count" => report["model_count"],
        "accepted_count" => report["accepted_count"],
        "review_required_count" => report["review_required_count"],
        "blocked_count" => report["blocked_count"],
        "unknown_model_count" => report["unknown_model_count"],
        "status_counts" => report["status_counts"],
        "validation_level_counts" => report["validation_level_counts"],
        "model_ids_by_status" => report["model_ids_by_status"],
        "model_ids_by_validation_level" => report["model_ids_by_validation_level"],
        "model_ids_by_intended_use" => report["model_ids_by_intended_use"],
        "model_id" => row["model_id"],
        "validation_level" => row["validation_level"],
        "model_status" => row["status"],
        "model_reason" => row["reason"],
        "source_model_acceptance_row" => row,
        "source_model_acceptance_report" => report
      }
      |> compact_map()
    end)
  end

  defp compact_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
