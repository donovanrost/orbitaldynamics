defmodule OrbitalDynamics.CampaignPlanner.SchedulerHandoffSourceReports.Rows do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignPlanner.SourceRowTuples

  def rows_with_source(manifests_with_sources) do
    manifests_with_sources
    |> Enum.flat_map(fn {source_path, manifest} ->
      manifest_trust_boundary =
        Map.get(manifest, "trust_boundary") || get_in(manifest, ["provenance", "trust_boundary"])

      manifest
      |> Map.get("rows", [])
      |> Enum.map(&Encoding.stringify_keys/1)
      |> Enum.map(fn row ->
        row =
          row
          |> Map.put(
            "_source_report_trust_boundary",
            trust_boundary(row, manifest_trust_boundary)
          )
          |> Map.put("_source_path", "#{source_path}.rows")

        {row, source_path}
      end)
    end)
  end

  def rows(manifests_with_sources) do
    manifests_with_sources
    |> rows_with_source()
    |> SourceRowTuples.rows()
  end

  def pressure_rows_with_source(manifests_with_sources) do
    manifests_with_sources
    |> rows_with_source()
    |> Enum.with_index(1)
    |> Enum.map(fn {{row, source_path}, index} ->
      {row, "#{source_path}.rows", index}
    end)
  end

  def trust_boundary(row, fallback \\ nil) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      get_in(row, ["source_review_row", "trust_boundary"]) ||
      get_in(row, ["source_review_row", "provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"] ||
      fallback
  end

  def put_source_report_trust_boundary(%{} = source, row) do
    Map.put(source, "_source_report_trust_boundary", trust_boundary(row))
  end
end
