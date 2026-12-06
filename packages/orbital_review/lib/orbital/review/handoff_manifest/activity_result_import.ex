defmodule Orbital.Review.HandoffManifest.ActivityResultImport do
  @moduledoc false

  alias Orbital.Review.HandoffManifest.ReviewPackageImport

  alias Orbital.Review.{
    Families.Support.JsonNormalization,
    HandoffManifest.SourceIdentifierPolicy
  }

  alias Orbital.Review.OperatorReview

  def from_planned_activity(activity, opts) do
    from_review_report(
      activity,
      opts,
      &OperatorReview.from_planned_activity/1,
      "planned_activity.v2",
      &(&1["id"] || &1["activity_id"]),
      "planned_activity"
    )
  end

  def from_realized_activity(activity, opts) do
    from_review_report(
      activity,
      opts,
      &OperatorReview.from_realized_activity/1,
      "realized_activity.v1",
      &(&1["id"] || &1["realized_activity_id"]),
      "realized_activity"
    )
  end

  def from_realized_state_snapshot(snapshot, opts) do
    from_review_report(
      snapshot,
      opts,
      &OperatorReview.from_realized_state_snapshot/1,
      "realized_state_snapshot.v2",
      &(&1["snapshot_id"] || get_in(&1, ["metadata", "snapshot_id"])),
      "realized_state_snapshot"
    )
  end

  def from_result_artifact(artifact, opts) do
    from_review_report(
      artifact,
      opts,
      &OperatorReview.from_result_artifact/1,
      "result_artifact.v2",
      &SourceIdentifierPolicy.result_artifact/1,
      "result_artifact"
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
