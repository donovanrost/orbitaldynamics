defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineDependencyImpactCollection do
  @moduledoc false

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, sorted_string_values: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EmbeddedRowFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @summary_keys [
    "source_timeline_dependency_impact_summary",
    "timeline_dependency_impact_summary"
  ]

  @review_types {"timeline_dependency_impact_review", "review_timeline_dependency_impact"}

  # Where review rows embed the dependency impact, per review kind.
  @review_row_paths %{
    "operator_review_package" => "rows.source_timeline_dependency_impact",
    "cadence_import_manifest" => "rows.source_review_row.source_timeline_dependency_impact"
  }

  @row_defaults [
    "dependency_impact_status",
    "required_operator_action",
    "activity_id",
    "timeline_id",
    "activity_type"
  ]

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> TimelineCollection.direct_entries(@summary_keys, &entries/2)
    |> Kernel.++(
      refresh
      |> source_result_artifacts_fun.()
      |> Enum.flat_map(fn {path, artifact} ->
        TimelineCollection.nested_entries(
          path,
          TimelineCollection.stringify_keys(artifact),
          @summary_keys,
          &entries/2,
          inherit_result_artifact_trust_boundary_fun
        )
      end)
    )
    |> Kernel.++(
      TimelineCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        &TimelineCollection.stringify_keys/1,
        &review_entries/3
      )
    )
    |> TimelineCollection.accepted_reports(&summary?/1, &TimelineCollection.stringify_keys/1)
  end

  defp entries(path, value) do
    TimelineCollection.entries(path, value, &stringify_keys/1, &summary?/1)
  end

  defp summary?(%{} = summary) do
    model = Map.get(summary, "model") || Map.get(summary, :model)
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)

    rows =
      Map.get(summary, "dependency_impact_rows") || Map.get(summary, :dependency_impact_rows)

    is_list(rows) and
      (model == "artifact_only_timeline_dependency_impact_summary" or
         schema_contract in [nil, "timeline_dependency_impact_summary.v1"])
  end

  defp summary?(_summary), do: false

  ## Operator review packages and cadence import manifests

  defp review_entries(path, value, kind) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      review_summary(entry_path, stringify_keys(entry_value), kind)
    end)
  end

  defp review_summary(path, %{} = artifact, kind) do
    row_path = Map.fetch!(@review_row_paths, kind)

    EmbeddedRowFallbacks.from_rows(
      "#{path}.#{row_path}",
      "#{kind}.#{row_path}",
      TimelineCollection.review_rows(
        artifact,
        kind,
        @review_types,
        &stringify_keys/1,
        &row_from_review_or_import_row/1
      ),
      artifact,
      fn path, source, rows, artifact -> {path, summary(source, rows, artifact)} end
    )
  end

  defp summary(source, rows, artifact) do
    %{
      "model" => "artifact_only_timeline_dependency_impact_summary",
      "source" => source,
      "source_artifact_type" => Map.get(artifact, "source_artifact_type"),
      "source_artifact_id" => Map.get(artifact, "source_artifact_id"),
      "dependency_impact_rows" => rows,
      "dependent_activity_count" => length(rows)
    }
    |> Map.merge(derived_fields(rows, artifact))
    |> TimelineCollection.maybe_put("provenance", Map.get(artifact, "provenance"))
    |> compact_map()
  end

  defp derived_fields(rows, artifact) do
    %{
      "source_dependent_activity_count" => Enum.count(rows, &(row_scope(&1) == "source")),
      "replacement_dependent_activity_count" =>
        Enum.count(rows, &(row_scope(&1) == "replacement")),
      "dependency_impact_status" => dependency_impact_status(rows),
      "impacted_source_activity_ids" => summary_values(rows, "impacted_source_activity_ids"),
      "impacted_source_timeline_ids" => summary_values(rows, "impacted_source_timeline_ids"),
      "impacted_dependency_activity_ids" =>
        summary_values(rows, "impacted_dependency_activity_ids"),
      "impacted_dependency_timeline_ids" =>
        summary_values(rows, "impacted_dependency_timeline_ids"),
      "impacted_exclusive_with_activity_ids" =>
        summary_values(rows, "impacted_exclusive_with_activity_ids"),
      "impacted_exclusive_with_timeline_ids" =>
        summary_values(rows, "impacted_exclusive_with_timeline_ids"),
      "trust_boundary" => TimelineCollection.trust_boundary(artifact, &stringify_keys/1)
    }
  end

  defp dependency_impact_status(rows) do
    if Enum.any?(rows, &(&1["dependency_impact_status"] == "review_required")) do
      "review_required"
    else
      "clear"
    end
  end

  defp summary_values(rows, field) do
    rows
    |> Enum.flat_map(fn %{} = row ->
      case Map.get(row, field) do
        values when is_list(values) -> values
        value when value in [nil, ""] -> []
        value -> [value]
      end
    end)
    |> sorted_string_values()
  end

  defp row_from_review_or_import_row(%{} = row) do
    embedded =
      cond do
        is_map(row["source_timeline_dependency_impact"]) ->
          row["source_timeline_dependency_impact"]

        is_map(get_in(row, ["source_review_row", "source_timeline_dependency_impact"])) ->
          get_in(row, ["source_review_row", "source_timeline_dependency_impact"])

        true ->
          %{}
      end
      |> stringify_keys()

    row
    |> Map.drop(["source_review_row", "source_timeline_dependency_impact"])
    |> Map.merge(embedded)
    |> Map.put_new("scope", row["dependency_impact_scope"])
    |> put_row_defaults(row)
    |> compact_map()
    |> case do
      impact_row when is_map(impact_row) ->
        if row_scope(impact_row) in ["source", "replacement"] or
             impact_row["dependency_impact_status"] not in [nil, ""] do
          impact_row
        end

      _impact_row ->
        nil
    end
  end

  defp row_from_review_or_import_row(_row), do: nil

  defp put_row_defaults(row, source_row) do
    Enum.reduce(@row_defaults, row, fn field, row ->
      Map.put_new(row, field, source_row[field])
    end)
  end

  defp row_scope(row) do
    case TimelineCollection.encode_value_preserving_lists(
           row["dependency_impact_scope"] || Map.get(row, "scope")
         ) do
      nil ->
        nil

      value ->
        value
        |> String.trim()
        |> String.downcase()
        |> String.replace(~r/[\s-]+/, "_")
        |> String.trim("_")
    end
  end

  defp stringify_keys(value), do: TimelineCollection.stringify_keys_preserving_lists(value)
end
