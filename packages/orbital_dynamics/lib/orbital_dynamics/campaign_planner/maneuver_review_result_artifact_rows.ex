defmodule OrbitalDynamics.CampaignPlanner.ManeuverReviewResultArtifactRows do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.SourceRowTuples

  def rows_with_source(artifact, source_path) do
    artifact = Encoding.stringify_keys(artifact)

    review_rows =
      [
        "source_maneuver_review_report",
        "maneuver_review_report"
      ]
      |> Enum.flat_map(fn report_key ->
        report = Map.get(artifact, report_key)

        report
        |> report_rows(artifact)
        |> Enum.map(fn row -> {row, "#{source_path}.#{report_key}.rows"} end)
      end)

    review_keys =
      review_rows
      |> Enum.map(fn {row, _row_source_path} -> row end)
      |> MapSet.new(&replay_identity(&1))

    recommendation_rows =
      artifact
      |> recommendation_review_rows()
      |> Enum.map(fn row ->
        row =
          row
          |> Encoding.stringify_keys()
          |> SourceEntries.inherit(artifact)
          |> Map.put_new(
            "_source_report_trust_boundary",
            Map.get(row, "trust_boundary") || get_in(row, ["provenance", "trust_boundary"])
          )

        {row, "#{source_path}.maneuver_recommendations"}
      end)

    review_rows ++
      Enum.reject(recommendation_rows, fn {row, _row_source_path} ->
        MapSet.member?(review_keys, replay_identity(row))
      end)
  end

  def rows(artifact, source_path) do
    artifact
    |> rows_with_source(source_path)
    |> SourceRowTuples.rows()
  end

  def replay_identity(row) do
    row = Encoding.stringify_keys(row)

    [
      row["maneuver_id"] || row["activity_id"],
      row["scenario_id"],
      row["epoch_s"],
      row["delta_v_km_s"],
      row["required_operator_action"] || row["action"]
    ]
    |> Encoding.encode_value()
  end

  defp report_rows(%{} = report, artifact) do
    report = Encoding.stringify_keys(report)

    report_trust_boundary =
      Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

    report
    |> Map.get("rows", [])
    |> List.wrap()
    |> Enum.map(fn row ->
      row
      |> Encoding.stringify_keys()
      |> SourceEntries.inherit(report)
      |> SourceEntries.inherit(artifact)
      |> Map.put_new("_source_report_trust_boundary", report_trust_boundary)
    end)
  end

  defp report_rows(_report, _artifact), do: []

  defp recommendation_review_rows(artifact) do
    case Map.get(artifact, "maneuver_recommendations", []) do
      [] ->
        []

      recommendations ->
        recommendations
        |> Orbital.Governance.ManeuverReview.report(
          source: "result_artifact.maneuver_recommendations",
          source_artifact_id: source_id(artifact)
        )
        |> Map.get("rows", [])
        |> List.wrap()
    end
  end

  defp source_id(artifact) do
    Enum.find_value(
      [
        Map.get(artifact, "id"),
        Map.get(artifact, "study_id"),
        get_in(artifact, ["run", "id"]),
        get_in(artifact, ["execution_report", "run_id"])
      ],
      &Encoding.encode_value(&1)
    )
  end
end
