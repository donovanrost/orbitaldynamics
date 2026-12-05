defmodule OrbitalDynamics.CampaignPlanner.OperationalTimelineSourceRows do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.SourceRowTuples

  def rows_with_source(reports_with_sources) do
    reports_with_sources
    |> Enum.flat_map(fn {report, source_path} ->
      trust_boundary =
        Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

      report
      |> Map.get("rows", [])
      |> Enum.map(&Encoding.stringify_keys/1)
      |> Enum.map(fn row ->
        row =
          row
          |> put_if_absent("trust_boundary", trust_boundary)
          |> Map.put("_source_report_trust_boundary", trust_boundary)

        {row, "#{source_path}.rows"}
      end)
    end)
  end

  def rows(reports_with_sources) do
    reports_with_sources
    |> rows_with_source()
    |> SourceRowTuples.rows()
  end

  def pressure_rows_with_source(reports_with_sources) do
    reports_with_sources
    |> rows_with_source()
    |> Enum.with_index(1)
    |> Enum.map(fn {{row, source_path}, index} ->
      row =
        row
        |> Map.put_new("review_type", "operational_timeline_review")

      {row, source_path, index}
    end)
  end

  defp put_if_absent(map, _key, value) when value in [nil, "", [], %{}], do: map

  defp put_if_absent(map, key, value) do
    Map.put_new(map, key, value)
  end
end
