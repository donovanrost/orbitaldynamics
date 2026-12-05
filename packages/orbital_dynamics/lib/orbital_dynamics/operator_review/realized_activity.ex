defmodule OrbitalDynamics.OperatorReview.RealizedActivity do
  @moduledoc false

  import OrbitalDynamics.OperatorReview.RowSupport, only: [build_package: 4]

  alias OrbitalDynamics.OperatorReview.TimelineFeedback
  alias OrbitalDynamics.OperatorReview.ValueEncoding

  def package(activity) do
    {rows, source_artifact_id, provenance} = package_input(activity)

    build_package(rows, "realized_activity.v1", source_artifact_id, provenance)
  end

  def package_input(activity) do
    activity = ValueEncoding.stringify_keys(activity || %{})

    report =
      OrbitalDynamics.TimelineFeedback.reconciliation([], [activity])

    rows =
      report
      |> Map.get("rows", [])
      |> TimelineFeedback.rows("realized_activity")

    {rows, source_artifact_id(activity), Map.get(activity, "provenance", %{})}
  end

  defp source_artifact_id(activity) do
    Map.get(activity, "id") || Map.get(activity, "realized_activity_id") || "realized_activity"
  end
end
