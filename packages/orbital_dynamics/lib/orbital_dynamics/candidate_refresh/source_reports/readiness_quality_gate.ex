defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ReadinessQualityGate do
  @moduledoc false

  # quality_gate_report.v1 reports (direct and result artifact reports, or
  # reports rebuilt from operational quality gate summaries, see
  # ReadinessQualityGate.Summaries) and operational_readiness_report.v1 reports
  # (direct and result artifact reports or readiness summaries, then reports
  # rebuilt from the operational readiness review rows of operator review
  # packages and cadence import manifests).

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection,
    only: [field: 2, maybe_put: 3, stringify_keys_preserving_lists: 1, trust_boundary: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReadinessQualityGate.Summaries
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection
  alias OrbitalDynamics.OperationalReadiness, as: OperationalReadinessReport

  @quality_gate_keys [
    "source_quality_gate_report",
    "quality_gate_report",
    "source_operational_quality_gate_summary",
    "operational_quality_gate_summary",
    "source_operational_quality_gate_unavailable_resource_summary",
    "operational_quality_gate_unavailable_resource_summary",
    "source_operational_quality_gate_operator_training_summary",
    "operational_quality_gate_operator_training_summary",
    "source_operational_quality_gate_schema_validation_summary",
    "operational_quality_gate_schema_validation_summary",
    "source_operational_quality_gate_import_readiness_summary",
    "operational_quality_gate_import_readiness_summary"
  ]

  @gate_count_fields [
    "gate_count",
    "passed_gate_count",
    "review_gate_count",
    "analysis_gate_count",
    "blocked_gate_count",
    "gate_status_counts",
    "gate_classification_counts"
  ]

  @operational_readiness_keys [
    "source_operational_readiness_report",
    "operational_readiness_report",
    "source_operational_import_eligibility_summary",
    "operational_import_eligibility_summary",
    "source_operational_readiness_gate_summary",
    "operational_readiness_gate_summary",
    "source_operational_execution_boundary_summary",
    "operational_execution_boundary_summary"
  ]

  @readiness_summaries [
    {"artifact_only_import_eligibility_summary", "operational_import_eligibility_summary.v1"},
    {"artifact_only_operational_readiness_gate_summary", "operational_readiness_gate_summary.v1"},
    {"artifact_only_operational_execution_boundary_summary",
     "operational_execution_boundary_summary.v1"}
  ]

  @readiness_summary_contracts Enum.map(@readiness_summaries, &elem(&1, 1))

  def quality_gate_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_quality_gate_trust_boundary_fun
      ) do
    refresh
    |> ReportCollection.direct_reports(
      ReportCollection.direct_paths(@quality_gate_keys),
      &quality_gate_entries/2
    )
    |> Kernel.++(
      ReportCollection.artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_quality_gate_trust_boundary_fun,
        [:artifact | @quality_gate_keys],
        &quality_gate_entries/2
      )
    )
    |> ReportCollection.collect(&quality_gate_report?/1)
  end

  def operational_readiness_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> ReportCollection.direct_reports(
      ReportCollection.direct_paths(@operational_readiness_keys),
      &operational_readiness_entries/2
    )
    |> Kernel.++(
      ReportCollection.artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        [:artifact | @operational_readiness_keys],
        &operational_readiness_entries/2
      )
    )
    |> Kernel.++(
      ReportCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        operator_review: &operational_readiness_review_report(&1, &2, :operator_review),
        cadence_import: &operational_readiness_review_report(&1, &2, :cadence_import),
        direct_first: true
      )
    )
    |> ReportCollection.collect(&operational_readiness_report?/1)
  end

  # -- quality gate -------------------------------------------------------------

  defp quality_gate_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    readiness_level = field(report, :readiness_level)
    import_classification = field(report, :import_classification)

    schema_contract in [nil, "quality_gate_report.v1"] and
      (readiness_level not in [nil, ""] or import_classification not in [nil, ""] or
         Enum.any?(@gate_count_fields, &Map.has_key?(report, &1)))
  end

  defp quality_gate_report?(_report), do: false

  defp quality_gate_entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = stringify_keys_preserving_lists(entry_value)

      if quality_gate_report?(report) do
        {entry_path, report}
      else
        case Summaries.report(report) do
          nil -> nil
          summary_report -> {entry_path, summary_report}
        end
      end
    end)
  end

  # -- operational readiness ----------------------------------------------------

  defp operational_readiness_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    readiness_level = field(report, :readiness_level)
    import_classification = field(report, :import_classification)
    source_summary_schema_contract = field(report, :source_summary_schema_contract)

    (schema_contract in [nil, "operational_readiness_report.v1"] and
       (readiness_level not in [nil, ""] or import_classification not in [nil, ""])) or
      source_summary_schema_contract in @readiness_summary_contracts
  end

  defp operational_readiness_report?(_report), do: false

  defp readiness_summary?(%{} = summary) do
    model = field(summary, :model)
    schema_contract = field(summary, :schema_contract)
    gate_count = field(summary, :gate_count)

    (is_integer(gate_count) or is_float(gate_count)) and
      Enum.any?(@readiness_summaries, fn {expected_model, expected_contract} ->
        model == expected_model or schema_contract == expected_contract
      end)
  end

  defp readiness_summary?(_summary), do: false

  defp operational_readiness_entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = stringify_keys_preserving_lists(entry_value)

      cond do
        readiness_summary?(report) -> {entry_path, report_from_readiness_summary(report)}
        operational_readiness_report?(report) -> {entry_path, report}
        true -> nil
      end
    end)
  end

  defp report_from_readiness_summary(%{} = summary) do
    summary = stringify_keys_preserving_lists(summary)

    summary
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  defp operational_readiness_review_report(path, package, review) do
    package = stringify_keys_preserving_lists(package)

    rows =
      package
      |> Map.get("rows", [])
      |> Enum.map(&stringify_keys_preserving_lists/1)
      |> Enum.filter(&operational_readiness_review_row?(&1, review))

    report_from_review_rows("#{path}.rows.source_operational_readiness_report", rows, package)
  end

  defp operational_readiness_review_row?(row, :operator_review),
    do: row["review_type"] == "operational_readiness_review"

  defp operational_readiness_review_row?(row, :cadence_import) do
    row["source_review_type"] == "operational_readiness_review" or
      row["import_action"] == "review_operational_readiness"
  end

  defp report_from_review_rows(_path, [], _artifact), do: nil

  defp report_from_review_rows(path, rows, artifact) do
    report =
      case rows |> Enum.map(&embedded_readiness_report/1) |> Enum.reject(&is_nil/1) do
        [embedded_report | _reports] ->
          stringify_keys_preserving_lists(embedded_report)

        [] ->
          artifact
          |> stringify_keys_preserving_lists()
          |> Map.put("rows", rows)
          |> OperationalReadinessReport.report()
      end

    artifact = stringify_keys_preserving_lists(artifact)

    report =
      report
      |> Map.put("source", "preserved_operational_readiness_review_rows")
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put("trust_boundary", trust_boundary(stringify_keys_preserving_lists(artifact)))
      |> compact_map()

    {path, report}
  end

  defp embedded_readiness_report(%{} = row) do
    cond do
      is_map(get_in(row, ["source_review_row", "source_operational_readiness_report"])) ->
        get_in(row, ["source_review_row", "source_operational_readiness_report"])

      is_map(row["source_operational_readiness_report"]) ->
        row["source_operational_readiness_report"]

      true ->
        nil
    end
  end

  defp embedded_readiness_report(_row), do: nil
end
