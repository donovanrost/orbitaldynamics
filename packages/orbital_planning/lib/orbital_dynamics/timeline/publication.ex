defmodule OrbitalDynamics.Timeline.Publication do
  @moduledoc """
  Builds the `timeline_publication_summary.v1` artifact.
  """

  alias Orbital.Artifact.Encoding

  @diff_summary_schema_contract OrbitalDynamics.Timeline.Model.diff_summary_schema_contract()
  @dependency_impact_summary_schema_contract OrbitalDynamics.Timeline.Model.dependency_impact_summary_schema_contract()
  @publication_summary_schema_contract OrbitalDynamics.Timeline.Model.publication_summary_schema_contract()

  @doc """
  Builds artifact-only plan publication metadata for downstream handoff.

  The summary records deterministic publication identity, sequence,
  supersession, downstream invalidation, and dependency-impact evidence without
  publishing notifications, granting authority, or mutating schedules.
  """
  def publication_summary(source_artifact, opts \\ [])

  @doc false
  def publication_summary(%{} = source_artifact, opts) when is_list(opts) do
    source_artifact = Encoding.stringify_keys(source_artifact)
    source_artifact_id = publication_source_artifact_id(source_artifact, opts)
    source_artifact_type = publication_source_artifact_type(source_artifact)
    supersedes_artifact_ids = publication_stable_id_list(opts, :supersedes_artifact_ids)
    downstream_product_ids = publication_stable_id_list(opts, :downstream_product_ids)
    publication_sequence = publication_sequence!(opts)

    dependency_impact_summary =
      opts
      |> Keyword.get(:dependency_impact_summary)
      |> publication_dependency_impact_summary()

    timeline_diff_summary =
      opts
      |> Keyword.get(:timeline_diff_summary)
      |> publication_timeline_diff_summary()

    invalidated_downstream_product_ids =
      opts
      |> publication_stable_id_list(:invalidated_downstream_product_ids)
      |> publication_invalidation_ids(
        downstream_product_ids,
        dependency_impact_summary,
        supersedes_artifact_ids
      )

    invalidation_reason =
      publication_invalidation_reason(
        invalidated_downstream_product_ids,
        dependency_impact_summary,
        supersedes_artifact_ids
      )

    invalidated_downstream_product_ids_by_reason =
      publication_invalidation_ids_by_reason(
        invalidated_downstream_product_ids,
        invalidation_reason
      )

    publication_authority =
      opts
      |> Keyword.get(:publication_authority, "not_granted_by_summary")
      |> Encoding.encode_scalar()

    %{
      "schema_contract" => @publication_summary_schema_contract,
      "model" => "artifact_only_timeline_publication_summary",
      "validation_level" => "artifact_contract",
      "source" => source_artifact_type,
      "publication_id" =>
        publication_summary_id(source_artifact_id, publication_sequence, supersedes_artifact_ids),
      "publication_sequence" => publication_sequence,
      "publication_status" =>
        publication_status(invalidated_downstream_product_ids, dependency_impact_summary),
      "downstream_invalidation_status" =>
        publication_downstream_invalidation_status(invalidated_downstream_product_ids),
      "publication_authority" => publication_authority,
      "source_artifact_id" => source_artifact_id,
      "source_artifact_type" => source_artifact_type,
      "supersedes_artifact_ids" => supersedes_artifact_ids,
      "downstream_product_ids" => downstream_product_ids,
      "invalidated_downstream_product_ids" => invalidated_downstream_product_ids,
      "downstream_invalidation_reason_counts" =>
        publication_invalidation_reason_counts(invalidated_downstream_product_ids_by_reason),
      "invalidated_downstream_product_ids_by_reason" =>
        invalidated_downstream_product_ids_by_reason,
      "dependency_impact_status" =>
        Map.get(dependency_impact_summary, "dependency_impact_status", "not_evaluated"),
      "dependency_impact_row_count" =>
        dependency_impact_summary |> Map.get("dependency_impact_rows", []) |> length(),
      "source_timeline_dependency_impact_summary" =>
        publication_optional_source_timeline_dependency_impact_summary(dependency_impact_summary),
      "impacted_source_activity_ids" =>
        Map.get(dependency_impact_summary, "impacted_source_activity_ids", []),
      "impacted_source_timeline_ids" =>
        Map.get(dependency_impact_summary, "impacted_source_timeline_ids", []),
      "dependent_activity_ids" =>
        Map.get(dependency_impact_summary, "dependent_activity_ids", []),
      "dependent_timeline_ids" =>
        Map.get(dependency_impact_summary, "dependent_timeline_ids", []),
      "source_dependent_activity_ids" =>
        Map.get(dependency_impact_summary, "source_dependent_activity_ids", []),
      "source_dependent_timeline_ids" =>
        Map.get(dependency_impact_summary, "source_dependent_timeline_ids", []),
      "replacement_dependent_activity_ids" =>
        Map.get(dependency_impact_summary, "replacement_dependent_activity_ids", []),
      "replacement_dependent_timeline_ids" =>
        Map.get(dependency_impact_summary, "replacement_dependent_timeline_ids", []),
      "impacted_dependency_activity_ids" =>
        Map.get(dependency_impact_summary, "impacted_dependency_activity_ids", []),
      "impacted_dependency_timeline_ids" =>
        Map.get(dependency_impact_summary, "impacted_dependency_timeline_ids", []),
      "impacted_exclusive_with_activity_ids" =>
        Map.get(dependency_impact_summary, "impacted_exclusive_with_activity_ids", []),
      "impacted_exclusive_with_timeline_ids" =>
        Map.get(dependency_impact_summary, "impacted_exclusive_with_timeline_ids", []),
      "source_timeline_diff_summary" =>
        publication_optional_source_timeline_diff_summary(timeline_diff_summary),
      "timeline_diff_row_count" => Map.get(timeline_diff_summary, "row_count"),
      "timeline_diff_changed_count" => Map.get(timeline_diff_summary, "changed_count"),
      "timeline_diff_review_required_count" =>
        Map.get(timeline_diff_summary, "review_required_count"),
      "changed_field_counts" => Map.get(timeline_diff_summary, "changed_field_counts"),
      "changed_timeline_ids" =>
        timeline_diff_summary |> Map.get("changed_timeline_ids") |> publication_id_list(),
      "review_timeline_ids" =>
        timeline_diff_summary |> Map.get("review_timeline_ids") |> publication_id_list(),
      "timeline_ids_by_changed_field" =>
        timeline_diff_summary
        |> Map.get("timeline_ids_by_changed_field")
        |> publication_id_array_map(),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "notification_delivery" => "host_system_owned",
        "publication_authority" => publication_authority,
        "operator_authority" => "not_granted_by_summary"
      },
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits()
    }
    |> Encoding.compact_map()
  end

  @doc false
  def publication_summary(_source_artifact, _opts),
    do: raise(ArgumentError, "source artifact must be a map")

  defp publication_source_artifact_id(source_artifact, opts) do
    OrbitalDynamics.Timeline.PublicationIdentifierPolicy.publication_source_artifact_id(
      source_artifact,
      opts,
      &OrbitalDynamics.Activity.Normalize.stable_id_value/1
    )
  end

  defp publication_source_artifact_type(source_artifact) do
    OrbitalDynamics.Timeline.PublicationScalarInputPolicy.publication_source_artifact_type(
      source_artifact,
      &Encoding.encode_scalar/1
    )
  end

  defp publication_sequence!(opts) do
    OrbitalDynamics.Timeline.PublicationScalarInputPolicy.publication_sequence!(opts)
  end

  defp publication_stable_id_list(opts, key) do
    OrbitalDynamics.Timeline.PublicationIdentifierPolicy.publication_stable_id_list(
      opts,
      key,
      &OrbitalDynamics.Activity.Normalize.stable_id_value/1,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  defp publication_dependency_impact_summary(summary) do
    OrbitalDynamics.Timeline.PublicationSourceSummaryPolicy.publication_dependency_impact_summary(
      summary,
      &Encoding.stringify_keys/1,
      @dependency_impact_summary_schema_contract
    )
  end

  defp publication_optional_source_timeline_dependency_impact_summary(summary) do
    OrbitalDynamics.Timeline.PublicationSourceSummaryPolicy.publication_optional_source_timeline_dependency_impact_summary(
      summary
    )
  end

  defp publication_timeline_diff_summary(summary) do
    OrbitalDynamics.Timeline.PublicationSourceSummaryPolicy.publication_timeline_diff_summary(
      summary,
      &Encoding.stringify_keys/1,
      @diff_summary_schema_contract
    )
  end

  defp publication_optional_source_timeline_diff_summary(summary) do
    OrbitalDynamics.Timeline.PublicationSourceSummaryPolicy.publication_optional_source_timeline_diff_summary(
      summary
    )
  end

  defp publication_id_list(values) do
    OrbitalDynamics.Timeline.PublicationIdentifierPolicy.publication_id_list(
      values,
      &OrbitalDynamics.Activity.Normalize.stable_id_value/1,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  defp publication_id_array_map(values) do
    OrbitalDynamics.Timeline.PublicationIdentifierPolicy.publication_id_array_map(
      values,
      &OrbitalDynamics.Activity.Normalize.stable_id_value/1,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  defp publication_invalidation_ids(
         invalidated,
         downstream_product_ids,
         dependency_impact_summary,
         supersedes
       ) do
    OrbitalDynamics.Timeline.PublicationInvalidationPolicy.publication_invalidation_ids(
      invalidated,
      downstream_product_ids,
      dependency_impact_summary,
      supersedes
    )
  end

  defp publication_invalidation_reason(invalidated, dependency_impact_summary, supersedes) do
    OrbitalDynamics.Timeline.PublicationInvalidationPolicy.publication_invalidation_reason(
      invalidated,
      dependency_impact_summary,
      supersedes
    )
  end

  defp publication_invalidation_ids_by_reason(invalidated, reason) do
    OrbitalDynamics.Timeline.PublicationInvalidationPolicy.publication_invalidation_ids_by_reason(
      invalidated,
      reason
    )
  end

  defp publication_invalidation_reason_counts(ids_by_reason) do
    OrbitalDynamics.Timeline.PublicationInvalidationPolicy.publication_invalidation_reason_counts(
      ids_by_reason
    )
  end

  defp publication_status(invalidated_downstream_product_ids, dependency_impact_summary) do
    OrbitalDynamics.Timeline.PublicationInvalidationPolicy.publication_status(
      invalidated_downstream_product_ids,
      dependency_impact_summary
    )
  end

  defp publication_downstream_invalidation_status(invalidated_downstream_product_ids) do
    OrbitalDynamics.Timeline.PublicationInvalidationPolicy.publication_downstream_invalidation_status(
      invalidated_downstream_product_ids
    )
  end

  defp publication_summary_id(source_artifact_id, publication_sequence, supersedes_artifact_ids) do
    OrbitalDynamics.Timeline.PublicationInvalidationPolicy.publication_summary_id(
      source_artifact_id,
      publication_sequence,
      supersedes_artifact_ids
    )
  end
end
