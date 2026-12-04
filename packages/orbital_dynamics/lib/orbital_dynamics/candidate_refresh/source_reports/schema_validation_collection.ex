defmodule OrbitalDynamics.CandidateRefresh.SourceReports.SchemaValidationCollection do
  @moduledoc false

  # schema_validation_report.v1 reports: direct and result artifact reports
  # (schema_validation_batch_report.v1 batches unpacked into their reports),
  # then reports rebuilt from the schema validation review rows of operator
  # review packages and cadence import manifests.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection,
    only: [field: 2, maybe_put: 3, stringify_keys_preserving_lists: 1, trust_boundary: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection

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

  def reports(refresh, source_result_artifacts_fun, inherit_result_artifact_trust_boundary_fun) do
    refresh
    |> ReportCollection.direct_reports(@direct_paths, &entries/2)
    |> Kernel.++(
      ReportCollection.artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        @artifact_fields,
        &entries/2
      )
    )
    |> Kernel.++(
      ReportCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        operator_review: &review_report(&1, &2, :operator_review),
        cadence_import: &review_report(&1, &2, :cadence_import)
      )
    )
    |> ReportCollection.collect(&report?/1)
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
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = stringify_keys_preserving_lists(entry_value)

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
    value = stringify_keys_preserving_lists(value)

    batch_trust_boundary =
      Map.get(value, "trust_boundary") || get_in(value, ["provenance", "trust_boundary"])

    value
    |> Map.get("reports", [])
    |> List.wrap()
    |> Enum.with_index()
    |> Enum.flat_map(fn {entry, index} ->
      entry = stringify_keys_preserving_lists(entry)

      case stringify_keys_preserving_lists(Map.get(entry, "report", %{})) do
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

  defp review_report(path, package, review) do
    package = stringify_keys_preserving_lists(package)

    rows =
      package
      |> Map.get("rows", [])
      |> Enum.map(&stringify_keys_preserving_lists/1)
      |> Enum.filter(&review_row?(&1, review))

    report_from_rows("#{path}.rows.source_schema_validation_report", rows, package)
  end

  defp review_row?(row, :operator_review), do: row["review_type"] == "schema_validation_review"

  defp review_row?(row, :cadence_import) do
    row["source_review_type"] == "schema_validation_review" or
      row["import_action"] == "review_schema_validation"
  end

  defp report_from_rows(_path, [], _artifact), do: nil

  defp report_from_rows(path, rows, artifact) do
    report =
      case rows |> Enum.map(&embedded_report/1) |> Enum.reject(&is_nil/1) do
        [embedded_report | _reports] -> stringify_keys_preserving_lists(embedded_report)
        [] -> report_fields(rows)
      end

    artifact = stringify_keys_preserving_lists(artifact)

    report =
      report
      |> Map.put("source", "preserved_schema_validation_review_rows")
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put("trust_boundary", trust_boundary(artifact))
      |> compact_map()

    {path, report}
  end

  defp embedded_report(%{} = row) do
    cond do
      is_map(get_in(row, ["source_review_row", "source_schema_validation_report"])) ->
        get_in(row, ["source_review_row", "source_schema_validation_report"])

      is_map(row["source_schema_validation_report"]) ->
        row["source_schema_validation_report"]

      true ->
        nil
    end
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
        %{} = issue -> stringify_keys_preserving_lists(issue)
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
        %{} = remediation -> stringify_keys_preserving_lists(remediation)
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
