defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ReadinessQualityGate do
  @moduledoc false

  # quality_gate_report.v1 reports (direct and result artifact reports, or
  # reports rebuilt from operational quality gate summaries, see
  # ReadinessQualityGate.Summaries) and operational_readiness_report.v1 reports
  # (direct and result artifact reports or readiness summaries, then reports
  # rebuilt from the operational readiness review rows of operator review
  # packages and cadence import manifests).

  import OrbitalDynamics.CandidateRefresh.SourceReports.Collection, only: [field: 2]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReadinessQualityGate.Summaries
  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection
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

  @readiness_review_types {"operational_readiness_review", "review_operational_readiness"}

  def quality_gate_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_quality_gate_trust_boundary_fun
      ) do
    Collection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_quality_gate_trust_boundary_fun,
      direct: Collection.direct_paths(@quality_gate_keys),
      result_artifact: [:artifact | @quality_gate_keys],
      entries: &quality_gate_entries/2,
      report?: &quality_gate_report?/1
    )
  end

  def operational_readiness_reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@operational_readiness_keys),
      result_artifact: [:artifact | @operational_readiness_keys],
      entries: &operational_readiness_entries/2,
      review: &operational_readiness_review_report/3,
      review_build_order: :direct_first,
      report?: &operational_readiness_report?/1
    )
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
    Collection.entries(path, value, fn entry_path, entry_value ->
      report = Collection.encode(entry_value, :lists)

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
    Collection.entries(path, value, fn entry_path, entry_value ->
      report = Collection.encode(entry_value, :lists)

      cond do
        readiness_summary?(report) -> {entry_path, report_from_readiness_summary(report)}
        operational_readiness_report?(report) -> {entry_path, report}
        true -> nil
      end
    end)
  end

  defp report_from_readiness_summary(%{} = summary) do
    summary = Collection.encode(summary, :lists)

    summary
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  # The first readiness report a row embeds, else one built from the rows.
  defp operational_readiness_review_report(kind, path, container) do
    package = Collection.encode(container, :lists)

    Collection.rows_report(
      "#{path}.rows.source_operational_readiness_report",
      "preserved_operational_readiness_review_rows",
      Collection.matching_review_rows(package, kind, @readiness_review_types),
      package,
      &report_from_review_rows/4
    )
  end

  defp report_from_review_rows(path, source, rows, package) do
    report =
      case Collection.embedded_reports(rows, "source_operational_readiness_report") do
        [embedded_report | _reports] ->
          Collection.encode(embedded_report, :lists)

        [] ->
          package
          |> Collection.encode(:lists)
          |> Map.put("rows", rows)
          |> OperationalReadinessReport.report()
      end

    {path, report |> Map.put("source", source) |> Collection.with_review_provenance(package)}
  end
end
