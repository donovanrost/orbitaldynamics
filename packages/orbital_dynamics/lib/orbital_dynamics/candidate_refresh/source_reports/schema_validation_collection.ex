defmodule OrbitalDynamics.CandidateRefresh.SourceReports.SchemaValidationCollection do
  @moduledoc false

  # schema_validation_report.v1 reports: direct and result artifact reports
  # (schema_validation_batch_report.v1 batches unpacked into their reports),
  # then reports rebuilt from the schema validation review rows of operator
  # review packages and cadence import manifests.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.Collection, only: [field: 2]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @direct_paths [
    "accepted_planning_state.source_schema_validation_report",
    "accepted_planning_state.schema_validation_report",
    "mission_state.source_schema_validation_report",
    "mission_state.schema_validation_report",
    "accepted_planning_state.source_schema_validation_batch_report",
    "accepted_planning_state.schema_validation_batch_report",
    "mission_state.source_schema_validation_batch_report",
    "mission_state.schema_validation_batch_report",
    "source_schema_validation_report",
    "schema_validation_report",
    "source_schema_validation_batch_report",
    "schema_validation_batch_report"
  ]

  @artifact_fields [
    "source_schema_validation_report",
    "schema_validation_report",
    "source_schema_validation_batch_report",
    "schema_validation_batch_report"
  ]

  @validation_count_keys [
    "error_count",
    "warning_count",
    "remediation_count",
    "errors",
    "warnings"
  ]

  @review_types {"schema_validation_review", "review_schema_validation"}

  # Reports before batches below each direct scope, unlike `direct_paths/1`;
  # result artifacts contribute fields only, not the artifact itself.
  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: @direct_paths,
      result_artifact: @artifact_fields,
      entries: &entries/2,
      review: &review_report/3,
      report?: &report?/1
    )
  end

  defp report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    status = field(report, :status)
    has_validation_counts? = Enum.any?(@validation_count_keys, &Map.has_key?(report, &1))

    schema_contract in [nil, "schema_validation_report.v1"] and
      (status not in [nil, ""] or has_validation_counts?)
  end

  defp report?(_report), do: false

  defp batch_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    reports = field(report, :reports)

    schema_contract in [nil, "schema_validation_batch_report.v1"] and is_list(reports)
  end

  defp batch_report?(_report), do: false

  defp entries(path, value) do
    Collection.entries(path, value, fn entry_path, entry_value ->
      report = Collection.encode(entry_value, :lists)

      cond do
        report?(report) -> {entry_path, report}
        batch_report?(report) -> batch_entries(entry_path, report)
        true -> nil
      end
    end)
  end

  # A batch's reports, each knowing its batch entry path and inheriting the
  # batch's trust boundary.
  defp batch_entries(path, %{} = value) do
    value = Collection.encode(value, :lists)

    batch_trust_boundary =
      Map.get(value, "trust_boundary") || get_in(value, ["provenance", "trust_boundary"])

    value
    |> Map.get("reports", [])
    |> List.wrap()
    |> Enum.with_index()
    |> Enum.flat_map(fn {entry, index} ->
      entry = Collection.encode(entry, :lists)

      case Collection.encode(Map.get(entry, "report", %{}), :lists) do
        %{} = report when map_size(report) > 0 ->
          report =
            report
            |> Map.put_new("artifact_path", entry["path"])
            |> Map.put("batch_entry_path", entry["path"])
            |> maybe_put_inherited_trust_boundary(batch_trust_boundary)

          entries("#{path}.reports[#{index}].report", report)

        _report ->
          []
      end
    end)
  end

  defp maybe_put_inherited_trust_boundary(report, trust_boundary)
       when trust_boundary in [nil, ""],
       do: report

  defp maybe_put_inherited_trust_boundary(report, trust_boundary),
    do: Map.put_new(report, "trust_boundary", trust_boundary)

  # The first schema validation report a row embeds, else one built from the
  # rows.
  defp review_report(kind, path, container) do
    package = Collection.encode(container, :lists)

    Collection.rows_report(
      "#{path}.rows.source_schema_validation_report",
      "preserved_schema_validation_review_rows",
      Collection.matching_review_rows(package, kind, @review_types),
      package,
      &report_from_rows/4
    )
  end

  defp report_from_rows(path, source, rows, package) do
    report =
      case Collection.embedded_reports(rows, "source_schema_validation_report") do
        [embedded_report | _reports] -> Collection.encode(embedded_report, :lists)
        [] -> report_fields(rows)
      end

    {path, report |> Map.put("source", source) |> Collection.with_review_provenance(package)}
  end

  defp report_fields(rows) do
    errors = issues(rows, &error_row?/1)
    warnings = issues(rows, &warning_row?/1)
    remediation = rows |> Enum.map(&remediation_from_row/1) |> Enum.reject(&(&1 == %{}))

    %{
      "schema_contract" => "schema_validation_report.v1",
      "model" => "preserved_schema_validation_review_rows",
      "validation_mode" => row_value(rows, ["validation_mode"]),
      "validated_contract" => row_value(rows, ["validated_contract", "subject_id"]),
      "validated_artifact_family" => row_value(rows, ["validated_artifact_family"]),
      "status" => status_from_rows(rows),
      "error_count" => length(errors),
      "warning_count" => length(warnings),
      "errors" => errors,
      "warnings" => warnings,
      "artifact_path" => row_value(rows, ["artifact_path"]),
      "remediation_count" => length(remediation),
      "remediation" => remediation
    }
    |> compact_map()
  end

  defp issues(rows, row?) do
    rows
    |> Enum.filter(row?)
    |> Enum.map(&issue_from_row/1)
    |> Enum.reject(&(&1 == %{}))
  end

  defp error_row?(row) do
    row["issue_severity"] in [nil, "", "error"] and
      (row["validation_status"] == "fail" or row["schema_validation_gate_status"] == "fail" or
         row["issue_path"] not in [nil, ""] or is_map(row["source_validation_issue"]))
  end

  defp warning_row?(row), do: row["issue_severity"] == "warning"

  defp issue_from_row(row) do
    issue =
      case row["source_validation_issue"] do
        %{} = issue -> Collection.encode(issue, :lists)
        _issue -> %{}
      end

    issue
    |> Map.put_new("severity", row["issue_severity"])
    |> Map.put_new("path", row["issue_path"])
    |> Map.put_new("message", row["issue_message"])
    |> compact_map()
  end

  defp remediation_from_row(row) do
    remediation =
      case row["source_validation_remediation"] do
        %{} = remediation -> Collection.encode(remediation, :lists)
        _remediation -> %{}
      end

    remediation
    |> Map.put_new("path", row["issue_path"])
    |> Map.put_new("category", row["remediation_category"])
    |> Map.put_new("action", row["remediation_action"])
    |> Map.put_new("source_message", row["issue_message"])
    |> compact_map()
  end

  defp status_from_rows(rows) do
    cond do
      Enum.any?(rows, &error_row?/1) -> "fail"
      status = row_value(rows, ["validation_status", "schema_validation_gate_status"]) -> status
      true -> "fail"
    end
  end

  defp row_value(rows, fields) do
    Enum.find_value(rows, fn row ->
      Enum.find_value(fields, fn field ->
        case Map.get(row, field) do
          value when value in [nil, ""] -> nil
          value -> value
        end
      end)
    end)
  end
end
