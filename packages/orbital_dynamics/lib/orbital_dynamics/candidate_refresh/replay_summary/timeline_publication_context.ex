defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublicationContext do
  @moduledoc """
  Timeline publication context carried by quality gate and operational readiness
  summaries: publication, dependency impact and timeline diff fields, plus the
  branch-local publication pressure flags derived from them.
  """

  @count_map_fields ~w(
    publication_status_counts dependency_impact_status_counts publication_authority_counts
  )

  # {field, default}, in output order after the source artifact type counts.
  @copied_fields [
    {"publication_ids", []},
    {"source_artifact_ids", []},
    {"supersedes_artifact_ids", []},
    {"downstream_product_ids", []},
    {"invalidated_downstream_product_ids", []},
    {"dependency_impact_row_count", :integer},
    {"impacted_source_activity_ids", []},
    {"impacted_source_timeline_ids", []},
    {"dependent_activity_ids", []},
    {"dependent_timeline_ids", []},
    {"source_dependent_activity_ids", []},
    {"source_dependent_timeline_ids", []},
    {"replacement_dependent_activity_ids", []},
    {"replacement_dependent_timeline_ids", []},
    {"impacted_dependency_activity_ids", []},
    {"impacted_dependency_timeline_ids", []},
    {"impacted_exclusive_with_activity_ids", []},
    {"impacted_exclusive_with_timeline_ids", []},
    {"timeline_diff_row_count", :integer},
    {"timeline_diff_changed_count", :integer},
    {"timeline_diff_review_required_count", :integer},
    {"changed_field_counts", %{}},
    {"changed_timeline_ids", []},
    {"review_timeline_ids", []},
    {"timeline_ids_by_changed_field", %{}}
  ]

  @dependency_id_fields ~w(
    impacted_source_activity_ids impacted_source_timeline_ids dependent_activity_ids
    dependent_timeline_ids source_dependent_activity_ids source_dependent_timeline_ids
    replacement_dependent_activity_ids replacement_dependent_timeline_ids
    impacted_dependency_activity_ids impacted_dependency_timeline_ids
    impacted_exclusive_with_activity_ids impacted_exclusive_with_timeline_ids
  )

  @publication_map_fields ~w(
    publication_status_counts publication_authority_counts
    timeline_publication_source_artifact_type_counts
  )

  @publication_id_fields ~w(
    publication_ids source_artifact_ids supersedes_artifact_ids downstream_product_ids
  )

  @doc """
  Copies the publication context out of `summary`. When
  `allow_source_artifact_type_fallback?`, a missing
  `"timeline_publication_source_artifact_type_counts"` falls back to
  `"source_artifact_type_counts"`.
  """
  def fields(summary, allow_source_artifact_type_fallback?) do
    count_maps = Map.new(@count_map_fields, &{&1, Map.get(summary, &1, %{})})

    source_artifact_type_counts =
      source_artifact_type_counts(summary, allow_source_artifact_type_fallback?)

    fields =
      @copied_fields
      |> Map.new(fn
        {field, :integer} -> {field, summary_integer(summary, field)}
        {field, default} -> {field, Map.get(summary, field, default)}
      end)
      |> Map.merge(count_maps)
      |> Map.put("timeline_publication_source_artifact_type_counts", source_artifact_type_counts)

    Map.merge(fields, pressure_fields(fields))
  end

  defp source_artifact_type_counts(summary, true) do
    Map.get(
      summary,
      "timeline_publication_source_artifact_type_counts",
      Map.get(summary, "source_artifact_type_counts", %{})
    )
  end

  defp source_artifact_type_counts(summary, false),
    do: Map.get(summary, "timeline_publication_source_artifact_type_counts", %{})

  defp pressure_fields(fields) do
    dependency_pressure = dependency_pressure?(fields)
    changed_field_pressure = changed_field_pressure?(fields)
    invalidation_pressure = invalidation_pressure?(fields)
    review_pressure = review_pressure?(fields, dependency_pressure)

    publication_pressure =
      publication_pressure?(fields) or dependency_pressure or changed_field_pressure or
        invalidation_pressure or review_pressure

    %{
      "branch_local_timeline_publication_pressure" => publication_pressure,
      "branch_local_timeline_publication_dependency_pressure" => dependency_pressure,
      "branch_local_timeline_publication_changed_field_pressure" => changed_field_pressure,
      "branch_local_timeline_publication_invalidation_pressure" => invalidation_pressure,
      "branch_local_timeline_publication_review_pressure" => review_pressure
    }
  end

  defp dependency_pressure?(fields) do
    fields["dependency_impact_row_count"] > 0 or
      Enum.any?(@dependency_id_fields, &(fields[&1] != [])) or
      summary_integer(fields["dependency_impact_status_counts"], "review_required") > 0
  end

  defp changed_field_pressure?(fields) do
    fields["timeline_diff_row_count"] + fields["timeline_diff_changed_count"] > 0 or
      map_size(fields["changed_field_counts"]) > 0 or
      fields["changed_timeline_ids"] != [] or
      map_size(fields["timeline_ids_by_changed_field"]) > 0
  end

  defp invalidation_pressure?(fields) do
    fields["invalidated_downstream_product_ids"] != [] or
      summary_integer(
        fields["publication_status_counts"],
        "published_with_downstream_invalidations"
      ) > 0
  end

  defp review_pressure?(fields, dependency_pressure) do
    fields["timeline_diff_review_required_count"] > 0 or
      fields["review_timeline_ids"] != [] or
      summary_integer(fields["publication_status_counts"], "review_required") > 0 or
      dependency_pressure
  end

  defp publication_pressure?(fields) do
    Enum.any?(@publication_map_fields, &(map_size(fields[&1]) > 0)) or
      Enum.any?(@publication_id_fields, &(fields[&1] != []))
  end

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0
end
