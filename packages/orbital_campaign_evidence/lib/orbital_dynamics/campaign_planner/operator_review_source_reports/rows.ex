defmodule OrbitalDynamics.CampaignPlanner.OperatorReviewSourceReports.Rows do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    OperationalFeedbackSourceMetadata,
    SourceRowTuples
  }

  def rows_with_source(packages_with_sources) do
    packages_with_sources
    |> Enum.flat_map(fn {source_path, package} ->
      trust_boundary =
        Map.get(package, "trust_boundary") || get_in(package, ["provenance", "trust_boundary"])

      package
      |> Map.get("rows", [])
      |> Enum.map(&Encoding.stringify_keys/1)
      |> Enum.map(fn row ->
        row =
          row
          |> put_if_absent("trust_boundary", trust_boundary)
          |> Map.put("_source_report_trust_boundary", trust_boundary)
          |> Map.put("_source_path", "#{source_path}.rows")

        {row, source_path}
      end)
    end)
  end

  def pressure_rows_with_source(packages_with_sources) do
    packages_with_sources
    |> rows_with_source()
    |> Enum.with_index(1)
    |> Enum.map(fn {{row, source_path}, index} ->
      {row, "#{source_path}.rows", index}
    end)
  end

  def rows(packages_with_sources) do
    packages_with_sources
    |> rows_with_source()
    |> SourceRowTuples.rows()
  end

  def trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  def put_source_report_trust_boundary(%{} = source, row) do
    Map.put(source, "_source_report_trust_boundary", trust_boundary(row))
  end

  def all_operational_feedback_rows(packages_with_sources) do
    packages_with_sources
    |> rows()
    |> Enum.filter(&Map.has_key?(&1, "source_operational_feedback"))
  end

  def operational_feedback_rows(packages_with_sources) do
    packages_with_sources
    |> all_operational_feedback_rows()
    |> Enum.filter(fn row ->
      case Map.get(row, "source_operational_feedback") do
        %{} = feedback -> OperationalFeedbackSourceMetadata.data_keys(feedback) != []
        _feedback -> false
      end
    end)
  end

  defp put_if_absent(map, _key, value) when value in [nil, "", [], %{}], do: map

  defp put_if_absent(map, key, value) do
    case Map.get(map, key) do
      existing when existing in [nil, "", [], %{}] -> Map.put(map, key, value)
      _existing -> map
    end
  end
end
