defmodule Orbital.Timeline.Publication do
  @moduledoc """
  Builds the `timeline_publication_summary.v2` artifact.
  """

  alias Orbital.Artifact.Encoding

  @diff_summary_schema_contract Orbital.Activity.Timeline.Model.diff_summary_schema_contract()
  @dependency_impact_summary_schema_contract Orbital.Activity.Timeline.Model.dependency_impact_summary_schema_contract()
  @publication_summary_schema_contract Orbital.Activity.Timeline.Model.publication_summary_schema_contract()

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

    source_artifact_id =
      publication_source_artifact_id(
        source_artifact,
        opts
      )

    source_artifact_type =
      publication_source_artifact_type(source_artifact)

    supersedes_artifact_ids =
      publication_stable_id_list(
        opts,
        :supersedes_artifact_ids
      )

    downstream_product_ids =
      publication_stable_id_list(
        opts,
        :downstream_product_ids
      )

    publication_sequence =
      publication_sequence!(opts)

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
        publication_summary_id(
          source_artifact_id,
          publication_sequence,
          supersedes_artifact_ids
        ),
      "publication_sequence" => publication_sequence,
      "publication_status" =>
        publication_status(
          invalidated_downstream_product_ids,
          dependency_impact_summary
        ),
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
        timeline_diff_summary
        |> Map.get("changed_timeline_ids")
        |> publication_id_list(),
      "review_timeline_ids" =>
        timeline_diff_summary
        |> Map.get("review_timeline_ids")
        |> publication_id_list(),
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
      "model_limits" => Orbital.Activity.Timeline.Model.model_limits()
    }
    |> Encoding.compact_map()
  end

  @doc false
  def publication_summary(_source_artifact, _opts),
    do: raise(ArgumentError, "source artifact must be a map")

  defp publication_dependency_impact_summary(summary) do
    publication_dependency_impact_summary(
      summary,
      @dependency_impact_summary_schema_contract
    )
  end

  defp publication_timeline_diff_summary(summary) do
    publication_timeline_diff_summary(
      summary,
      @diff_summary_schema_contract
    )
  end

  defp publication_source_artifact_id(source_artifact, opts) do
    [
      Keyword.get(opts, :source_artifact_id),
      source_artifact["id"],
      source_artifact["artifact_id"],
      source_artifact["refresh_id"],
      source_artifact["summary_id"],
      source_artifact["plan_id"]
    ]
    |> Enum.flat_map(&Orbital.Activity.Timeline.Normalize.stable_id_value/1)
    |> List.first()
    |> case do
      nil -> "timeline_publication_source"
      value -> value
    end
  end

  defp publication_stable_id_list(opts, key) do
    opts
    |> Keyword.get(key, [])
    |> List.wrap()
    |> Enum.flat_map(&Orbital.Activity.Timeline.Normalize.stable_id_value/1)
    |> Orbital.Activity.Timeline.Rows.sorted_uniq()
  end

  defp publication_id_list(nil), do: nil

  defp publication_id_list(values) do
    values
    |> List.wrap()
    |> Enum.flat_map(&Orbital.Activity.Timeline.Normalize.stable_id_value/1)
    |> Orbital.Activity.Timeline.Rows.sorted_uniq()
  end

  defp publication_id_array_map(%{} = values) do
    values
    |> Enum.map(fn {key, ids} ->
      {to_string(key), publication_id_list(ids)}
    end)
    |> Enum.reject(fn {key, ids} -> key in ["", "nil"] or ids in [nil, []] end)
    |> Map.new()
  end

  defp publication_id_array_map(nil), do: nil

  defp publication_id_array_map(_values), do: %{}

  defp publication_invalidation_ids(
         [],
         downstream_product_ids,
         dependency_impact_summary,
         supersedes
       ) do
    cond do
      publication_dependency_impact_review_required?(dependency_impact_summary) ->
        downstream_product_ids

      supersedes != [] ->
        downstream_product_ids

      true ->
        []
    end
  end

  defp publication_invalidation_ids(
         invalidated,
         downstream_product_ids,
         _summary,
         _supersedes
       ) do
    unknown_ids = invalidated -- downstream_product_ids

    if unknown_ids == [] do
      invalidated
    else
      raise ArgumentError,
            "invalidated_downstream_product_ids must be included in downstream_product_ids"
    end
  end

  defp publication_invalidation_reason([], _dependency_impact_summary, _supersedes), do: nil

  defp publication_invalidation_reason(invalidated, dependency_impact_summary, supersedes)
       when invalidated != [] do
    cond do
      publication_dependency_impact_review_required?(dependency_impact_summary) ->
        "dependency_impact_review_required"

      supersedes != [] ->
        "superseded_publication"

      true ->
        "explicit_downstream_invalidation"
    end
  end

  defp publication_invalidation_ids_by_reason(_invalidated, nil), do: %{}

  defp publication_invalidation_ids_by_reason(invalidated, reason) do
    %{reason => invalidated}
  end

  defp publication_invalidation_reason_counts(ids_by_reason) do
    ids_by_reason
    |> Enum.map(fn {reason, ids} -> {reason, length(ids)} end)
    |> Map.new()
  end

  defp publication_dependency_impact_review_required?(%{
         "dependency_impact_status" => "review_required"
       }),
       do: true

  defp publication_dependency_impact_review_required?(_summary), do: false

  defp publication_status(invalidated_downstream_product_ids, dependency_impact_summary) do
    cond do
      invalidated_downstream_product_ids != [] ->
        "published_with_downstream_invalidations"

      publication_dependency_impact_review_required?(dependency_impact_summary) ->
        "review_required"

      true ->
        "published"
    end
  end

  defp publication_downstream_invalidation_status([]), do: "clear"

  defp publication_downstream_invalidation_status(_invalidated_downstream_product_ids),
    do: "invalidated"

  defp publication_summary_id(source_artifact_id, publication_sequence, supersedes_artifact_ids) do
    supersedes =
      case supersedes_artifact_ids do
        [] -> "initial"
        ids -> Enum.join(ids, "_")
      end

    "timeline_publication:#{publication_sequence}:#{source_artifact_id}:#{supersedes}"
  end

  defp publication_source_artifact_type(source_artifact) do
    [
      source_artifact["schema_contract"],
      source_artifact["artifact_type"],
      source_artifact["model"]
    ]
    |> Enum.map(&Orbital.Artifact.Encoding.encode_scalar/1)
    |> Enum.find(&(&1 not in [nil, ""]))
    |> case do
      nil -> "unknown_artifact"
      value -> value
    end
  end

  defp publication_sequence!(opts) do
    case Keyword.get(opts, :publication_sequence, Keyword.get(opts, :sequence, 1)) do
      value when is_integer(value) and value >= 0 ->
        value

      value when is_binary(value) ->
        case Integer.parse(value) do
          {integer, ""} when integer >= 0 -> integer
          _parsed -> raise ArgumentError, "publication_sequence must be a non-negative integer"
        end

      _value ->
        raise ArgumentError, "publication_sequence must be a non-negative integer"
    end
  end

  defp publication_dependency_impact_summary(%{} = summary, schema_contract) do
    summary
    |> Orbital.Artifact.Encoding.stringify_keys()
    |> case do
      %{"schema_contract" => ^schema_contract} = summary -> summary
      %{"model" => "artifact_only_timeline_dependency_impact_summary"} = summary -> summary
      _summary -> %{}
    end
  end

  defp publication_dependency_impact_summary(_summary, _schema_contract), do: %{}

  defp publication_optional_source_timeline_dependency_impact_summary(%{} = summary)
       when map_size(summary) > 0,
       do: summary

  defp publication_optional_source_timeline_dependency_impact_summary(_summary), do: nil

  defp publication_timeline_diff_summary(%{} = summary, schema_contract) do
    summary
    |> Orbital.Artifact.Encoding.stringify_keys()
    |> case do
      %{"schema_contract" => ^schema_contract} = summary -> summary
      %{"model" => "artifact_only_timeline_diff_summary"} = summary -> summary
      _summary -> %{}
    end
  end

  defp publication_timeline_diff_summary(_summary, _schema_contract), do: %{}

  defp publication_optional_source_timeline_diff_summary(summary) when summary == %{}, do: nil

  defp publication_optional_source_timeline_diff_summary(summary), do: summary
end
