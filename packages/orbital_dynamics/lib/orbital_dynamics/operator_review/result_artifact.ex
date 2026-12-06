defmodule OrbitalDynamics.OperatorReview.ResultArtifact do
  @moduledoc false

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [build_package: 4, review_id: 1, stringify_keys: 1]

  alias OrbitalDynamics.OperatorReview.ConstraintObjective
  alias OrbitalDynamics.OperatorReview.ExecutionReport
  alias OrbitalDynamics.OperatorReview.ManeuverReview

  def package(artifact) do
    {rows, source_artifact_id, provenance} = package_input(artifact)

    build_package(rows, "result_artifact.v2", source_artifact_id, provenance)
  end

  def package_input(artifact) do
    artifact = stringify_keys(artifact || %{})

    {
      rows(artifact),
      id(artifact),
      Map.get(artifact, "metadata", %{})
    }
  end

  def rows(%{} = artifact) do
    execution_rows(artifact) ++
      constraint_rows(artifact) ++
      ManeuverReview.result_artifact_rows(artifact)
  end

  def id(%{} = artifact) do
    review_id([
      "result_artifact",
      artifact["study_id"],
      get_in(artifact, ["run", "id"]) || get_in(artifact, ["execution_report", "run_id"])
    ])
  end

  defp execution_rows(artifact) do
    case Map.get(artifact, "execution_report") do
      %{} = report ->
        report
        |> stringify_keys()
        |> Map.put_new("study_id", Map.get(artifact, "study_id"))
        |> Map.put_new("run_id", get_in(artifact, ["run", "id"]))
        |> ExecutionReport.rows("result_artifact.execution_report.failed_scenarios")

      _value ->
        []
    end
  end

  defp constraint_rows(artifact) do
    artifact
    |> get_in(["constraint_report", "rows"])
    |> List.wrap()
    |> ConstraintObjective.constraint_rows("result_artifact.constraint_report.rows")
  end
end
