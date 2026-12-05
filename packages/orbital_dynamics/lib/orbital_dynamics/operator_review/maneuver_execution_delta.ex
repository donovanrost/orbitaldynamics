defmodule OrbitalDynamics.OperatorReview.ManeuverExecutionDelta do
  @moduledoc false

  import OrbitalDynamics.OperatorReview.RowSupport, only: [build_package: 4]

  alias OrbitalDynamics.OperatorReview.TimelineFeedback
  alias OrbitalDynamics.OperatorReview.ValueEncoding

  def package(delta) do
    {rows, source_artifact_id, provenance} = package_input(delta)

    build_package(rows, "maneuver_execution_delta.v1", source_artifact_id, provenance)
  end

  def package_input(delta) do
    delta = ValueEncoding.stringify_keys(delta || %{})

    realized_activity =
      delta
      |> Map.put_new("id", Map.get(delta, "activity_id"))
      |> Map.put_new("type", "impulsive_burn")

    report =
      OrbitalDynamics.TimelineFeedback.reconciliation([], [realized_activity])

    rows =
      report
      |> Map.get("rows", [])
      |> TimelineFeedback.rows("maneuver_execution_delta")

    {rows, source_artifact_id(delta), Map.get(delta, "provenance", %{})}
  end

  defp source_artifact_id(delta) do
    Map.get(delta, "id") || Map.get(delta, "activity_id") || "maneuver_execution_delta"
  end
end
