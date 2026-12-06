defmodule OrbitalDynamics.HandoffManifest.ManeuverReviewImport do
  @moduledoc false

  alias OrbitalDynamics.HandoffManifest.ReviewPackageImport

  alias OrbitalDynamics.HandoffManifest.JsonNormalization
  alias OrbitalDynamics.OperatorReview

  def from_maneuver_recommendation(recommendation, opts) do
    from_review_report(
      recommendation,
      opts,
      &OperatorReview.from_maneuver_recommendation/1,
      "maneuver_recommendation.v1",
      &(&1["id"] || &1["maneuver_id"]),
      "maneuver_recommendation"
    )
  end

  def from_maneuver_execution_delta(delta, opts) do
    from_review_report(
      delta,
      opts,
      &OperatorReview.from_maneuver_execution_delta/1,
      "maneuver_execution_delta.v1",
      &(&1["id"] || &1["activity_id"]),
      "maneuver_execution_delta"
    )
  end

  def from_maneuver_review_report(report, opts) do
    from_review_report(
      report,
      opts,
      &OperatorReview.from_maneuver_review_report/1,
      "maneuver_review_report.v2",
      &(&1["id"] || &1["source_artifact_id"] || &1["source"]),
      "maneuver_review_report"
    )
  end

  defp from_review_report(
         artifact,
         opts,
         review,
         source_type,
         source_id,
         fallback
       ) do
    artifact = JsonNormalization.stringify_keys(artifact)
    selected_source_id = Keyword.get(opts, :source_artifact_id, source_id.(artifact))

    ReviewPackageImport.from_review_report(
      review.(artifact),
      opts,
      source_type,
      selected_source_id || fallback
    )
  end
end
