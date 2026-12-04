defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineDiffIntegrity.IntegrityReport do
  @moduledoc false
  # Values read from one `timeline_integrity_report.v1`: its rows' statuses and
  # required actions, the integrity issues they record and the activity, timeline
  # and group ids those issues name. Explicit report fields are used when the report
  # has no rows (or its rows record no issues).

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      count_source_report_values: 1,
      normalize_trust_boundaries: 1,
      numeric_report_count: 2,
      source_field_values: 2,
      source_report_trust_boundaries: 1,
      source_rows: 1
    ]

  # Issue classes: the report's fallback count field and the issue types in the class.
  @issue_classes %{
    dependency:
      {"dependency_issue_count",
       [
         "missing_dependency_activity",
         "missing_dependency_timeline",
         "self_dependency_activity",
         "self_dependency_timeline",
         "duplicate_dependency_activity",
         "duplicate_dependency_timeline",
         "dependency_cycle",
         "dependency_order_violation"
       ]},
    exclusivity:
      {"exclusivity_issue_count",
       [
         "duplicate_exclusivity_activity",
         "duplicate_exclusivity_timeline",
         "exclusivity_overlap",
         "exclusivity_group_overlap"
       ]}
  }

  def row_count(report) do
    case source_rows(report) do
      [] -> numeric_report_count(report, "row_count")
      rows -> length(rows)
    end
  end

  def review_count(report) do
    case source_rows(report) do
      [] -> numeric_report_count(report, "timeline_integrity_review_count")
      rows -> Enum.count(rows, &review_required?/1)
    end
  end

  def value_counts(report, report_field, row_field) do
    case source_rows(report) do
      [] -> Map.get(report, report_field)
      rows -> rows |> Enum.map(&Map.get(&1, row_field)) |> count_source_report_values()
    end
  end

  def issue_count(report) do
    case issue_types(report) do
      [] -> numeric_report_count(report, "timeline_integrity_issue_count")
      issue_types -> length(issue_types)
    end
  end

  def issue_class_count(report, class) do
    {report_field, class_issue_types} = Map.fetch!(@issue_classes, class)

    report
    |> issue_types()
    |> Enum.count(&(NormalizedToken.value(&1) in class_issue_types))
    |> case do
      0 -> numeric_report_count(report, report_field)
      count -> count
    end
  end

  def issue_type_counts(report) do
    case issue_types(report) do
      [] -> Map.get(report, "timeline_integrity_issue_type_counts")
      issue_types -> count_source_report_values(issue_types)
    end
  end

  # Ids named under any of `fields`, from the rows when they name any.
  def id_counts(report, fields) do
    report_ids = field_values(report, fields)
    row_ids = report |> source_rows() |> Enum.flat_map(&field_values(&1, fields))
    count_source_report_values(if row_ids == [], do: report_ids, else: row_ids)
  end

  # Like `id_counts/2`, counting each id at most once per row (or report).
  def unique_id_counts(report, fields) do
    report_ids = report |> field_values(fields) |> Enum.uniq()

    row_ids =
      report |> source_rows() |> Enum.flat_map(&(&1 |> field_values(fields) |> Enum.uniq()))

    count_source_report_values(if row_ids == [], do: report_ids, else: row_ids)
  end

  def trust_boundaries(%{"rows" => rows} = report) when is_list(rows) do
    report
    |> source_rows()
    |> Enum.flat_map(fn row ->
      [
        row["source_trust_boundary"],
        row["trust_boundary"],
        get_in(row, ["source_timeline_integrity", "trust_boundary"]),
        get_in(row, ["source_timeline_integrity", "provenance", "trust_boundary"])
      ]
    end)
    |> Kernel.++([
      Map.get(report, "trust_boundary"),
      get_in(report, ["provenance", "trust_boundary"])
    ])
    |> normalize_trust_boundaries()
  end

  def trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])
  def trust_boundaries(_report), do: []

  defp review_required?(row) do
    NormalizedToken.value(Map.get(row, "timeline_integrity_status")) == "review_required" or
      Map.get(row, "required_operator_action") not in [nil, "", "none"]
  end

  # Issue types from the rows' issue entries, or their issue type lists.
  defp issue_types(report) do
    report
    |> source_rows()
    |> Enum.flat_map(fn row ->
      case Map.get(row, "timeline_integrity_issues", []) do
        issues when is_list(issues) and issues != [] ->
          issues
          |> Enum.map(&EncodedValue.stringify_keys/1)
          |> Enum.flat_map(&source_field_values(&1, "type"))

        _issues ->
          source_field_values(row, "timeline_integrity_issue_types")
      end
    end)
  end

  defp field_values(source, fields), do: Enum.flat_map(fields, &source_field_values(source, &1))
end
