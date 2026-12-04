defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineDependencyImpactCollection do
  @moduledoc false

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, sorted_string_values: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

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

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@summary_keys),
      result_artifact: [:artifact_as_is | @summary_keys],
      entries: :lists,
      review: &review_summary/3,
      review_build_order: :direct_first,
      report?: &summary?/1
    )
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

  defp review_summary(kind, path, container) do
    artifact = encode(container)
    row_path = Map.fetch!(@review_row_paths, kind)

    Collection.rows_report(
      "#{path}.#{row_path}",
      "#{kind}.#{row_path}",
      Collection.review_rows(artifact, kind, @review_types, &row_from_review_or_import_row/1),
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
    |> Collection.maybe_put("provenance", Map.get(artifact, "provenance"))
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
      "trust_boundary" => Collection.trust_boundary(artifact, :lists)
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
      |> encode()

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

  defp row_scope(row),
    do: Collection.normalized_token(row["dependency_impact_scope"] || Map.get(row, "scope"))

  defp encode(value), do: Collection.encode(value, :lists)
end
