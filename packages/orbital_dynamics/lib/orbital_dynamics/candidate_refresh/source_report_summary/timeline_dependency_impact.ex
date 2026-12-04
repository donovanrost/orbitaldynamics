defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineDependencyImpact do
  @moduledoc false
  # Summarizes the `timeline_dependency_impact_summary.v1` inputs of a candidate
  # refresh. Counts and identifiers come from a summary's `dependency_impact_rows`
  # when it has any, and from its own fields otherwise.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      merge_count_maps: 1,
      normalize_trust_boundaries: 1,
      numeric_report_count: 2,
      source_field_values: 2,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  @numeric_counts [
    "source_activity_count",
    "replacement_activity_count",
    "changed_source_activity_count",
    "changed_source_timeline_count"
  ]

  # Rows counted by scope: {summary field, row scope}.
  @scope_counts [
    {"source_dependent_activity_count", "source"},
    {"replacement_dependent_activity_count", "replacement"}
  ]

  # Rows counted by value: {summary field, row field}.
  @row_value_counts [
    {"dependency_impact_status_counts", "dependency_impact_status"},
    {"dependency_impact_scope_counts", "scope"},
    {"required_operator_action_counts", "required_operator_action"}
  ]

  # Identifiers counted by value: {summary field, fields read from each row (or the
  # summary), whether a row counts an identifier once}.
  @id_counts [
    {"impacted_source_activity_id_counts",
     ["impacted_source_activity_ids", "impacted_source_activity_id"], false},
    {"impacted_source_timeline_id_counts",
     ["impacted_source_timeline_ids", "impacted_source_timeline_id"], false},
    {"impacted_dependency_activity_id_counts",
     ["impacted_dependency_activity_ids", "impacted_dependency_activity_id"], false},
    {"impacted_dependency_timeline_id_counts",
     ["impacted_dependency_timeline_ids", "impacted_dependency_timeline_id"], false},
    {"impacted_exclusive_activity_id_counts",
     [
       "impacted_exclusive_with_activity_ids",
       "impacted_exclusive_activity_ids",
       "impacted_exclusive_activity_id"
     ], false},
    {"impacted_exclusive_timeline_id_counts",
     [
       "impacted_exclusive_with_timeline_ids",
       "impacted_exclusive_timeline_ids",
       "impacted_exclusive_timeline_id"
     ], false},
    {"dependent_activity_id_counts",
     [
       "dependent_activity_ids",
       "source_dependent_activity_ids",
       "replacement_dependent_activity_ids",
       "activity_id"
     ], true},
    {"dependent_timeline_id_counts",
     [
       "dependent_timeline_ids",
       "source_dependent_timeline_ids",
       "replacement_dependent_timeline_ids",
       "timeline_id"
     ], true}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "timeline_dependency_impact_summary.v1",
      "count" => length(sources),
      "row_count" => sum_report_count(reports, &row_count(&1, "row_count"))
    }

    trust_boundaries =
      reports
      |> Enum.flat_map(&report_trust_boundaries/1)
      |> normalize_trust_boundaries()

    numeric_counts =
      Map.new(@numeric_counts, fn field ->
        {field, sum_report_count(reports, &numeric_report_count(&1, field))}
      end)

    dependent_activity_count =
      sum_report_count(reports, &row_count(&1, "dependent_activity_count"))

    scope_counts =
      Map.new(@scope_counts, fn {field, scope} ->
        {field, sum_report_count(reports, &scope_count(&1, field, scope))}
      end)

    row_value_counts =
      Map.new(@row_value_counts, fn {field, row_field} ->
        {field,
         reports |> Enum.map(&row_value_counts(&1, field, row_field)) |> merge_count_maps()}
      end)

    id_counts =
      Map.new(@id_counts, fn {field, id_fields, unique_per_source?} ->
        {field, merge_id_counts(reports, id_fields, unique_per_source?)}
      end)

    source
    |> Map.merge(%{
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    })
    |> Map.merge(numeric_counts)
    |> Map.put("dependent_activity_count", dependent_activity_count)
    |> Map.merge(scope_counts)
    |> Map.merge(row_value_counts)
    |> Map.merge(id_counts)
    |> compact_map()
  end

  defp rows(report) do
    report
    |> Map.get("dependency_impact_rows", [])
    |> Enum.map(&EncodedValue.stringify_keys/1)
  end

  defp row_value(row, "scope"), do: Map.get(row, "scope") || row["dependency_impact_scope"]
  defp row_value(row, field), do: Map.get(row, field)

  defp row_count(report, field) do
    case rows(report) do
      [] -> numeric_report_count(report, field)
      rows -> length(rows)
    end
  end

  defp scope_count(report, field, scope) do
    case rows(report) do
      [] -> numeric_report_count(report, field)
      rows -> Enum.count(rows, &(&1 |> row_value("scope") |> NormalizedToken.value() == scope))
    end
  end

  defp row_value_counts(report, field, row_field) do
    case rows(report) do
      [] -> Map.get(report, field)
      rows -> rows |> Enum.map(&row_value(&1, row_field)) |> count_source_report_values()
    end
  end

  # Identifiers from the rows' `fields`, or the summary's when no row has any.
  defp merge_id_counts(reports, fields, unique_per_source?) do
    reports
    |> Enum.map(fn report ->
      report_ids = source_ids(report, fields, unique_per_source?)
      row_ids = report |> rows() |> Enum.flat_map(&source_ids(&1, fields, unique_per_source?))

      if(row_ids == [], do: report_ids, else: row_ids)
      |> count_source_report_values()
    end)
    |> merge_count_maps()
  end

  defp source_ids(source, fields, unique?) do
    ids = Enum.flat_map(fields, &source_field_values(source, &1))
    if unique?, do: Enum.uniq(ids), else: ids
  end

  defp report_trust_boundaries(%{"dependency_impact_rows" => rows} = report)
       when is_list(rows) do
    rows
    |> Enum.flat_map(fn row ->
      row = EncodedValue.stringify_keys(row)

      [
        row["source_trust_boundary"],
        row["trust_boundary"],
        get_in(row, ["source_timeline_dependency_impact", "trust_boundary"]),
        get_in(row, ["source_timeline_dependency_impact", "provenance", "trust_boundary"])
      ]
    end)
    |> Kernel.++([
      Map.get(report, "trust_boundary"),
      get_in(report, ["provenance", "trust_boundary"])
    ])
    |> normalize_trust_boundaries()
  end

  defp report_trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])
  defp report_trust_boundaries(_report), do: []
end
