defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineDiffCollection do
  @moduledoc false

  # timeline_diff_report.v1 reports and summaries (as reports): direct reports
  # and summaries, result artifacts themselves and their nested summaries and
  # reports (inheriting the artifact's trust boundary at the report's top
  # level), timeline diff reports rebuilt from transition application reports'
  # applications, then reports rebuilt from timeline diff review rows.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineTransitionApplicationCollection

  @direct_keys [
    "source_timeline_diff_report",
    "timeline_diff_report",
    "source_timeline_diff_summary",
    "timeline_diff_summary"
  ]

  @nested_keys [
    "source_timeline_diff_summary",
    "timeline_diff_summary",
    "source_timeline_diff_report",
    "timeline_diff_report"
  ]

  @transition_application_keys [
    "source_timeline_transition_application_report",
    "timeline_transition_application_report"
  ]

  @review_types {"timeline_diff_review", "review_timeline_diff"}

  # Where review rows embed the transition application, per review kind.
  @review_row_paths %{
    "operator_review_package" => "rows",
    "cadence_import_manifest" => "rows.source_review_row"
  }

  @row_defaults [
    "diff_status",
    "timeline_id",
    "source_activity_id",
    "replacement_activity_id",
    "source_activity_type",
    "replacement_activity_type",
    "source_activity_context",
    "replacement_activity_context"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    refresh
    |> Collection.direct_entries(Collection.direct_paths(@direct_keys), &entries/2)
    |> Kernel.++(
      Collection.result_artifact_entries(
        refresh,
        source_result_artifacts_fun,
        &inherit_top_level_trust_boundary/2,
        [:artifact_as_is | @nested_keys],
        &entries/2,
        :lists
      ) ++
        transition_application_reports(refresh, source_result_artifacts_fun) ++
        Collection.review_entries(
          refresh,
          source_result_artifacts_fun,
          inherit_fun,
          &review_report/3,
          build_order: :direct_first
        )
    )
    |> Collection.collect(&report?/1)
  end

  # Unlike the shared result artifact trust boundary, this one is put at the
  # report's top level.
  defp inherit_top_level_trust_boundary(report, artifact) when is_map(report) do
    case Collection.trust_boundary(artifact, :lists) do
      nil -> encode(report)
      trust_boundary -> report |> encode() |> Map.put_new("trust_boundary", trust_boundary)
    end
  end

  defp inherit_top_level_trust_boundary(report, _artifact), do: report

  # Direct transition application reports and those of result artifacts
  # (themselves and their field, not inheriting a trust boundary).
  defp transition_application_reports(refresh, source_result_artifacts_fun) do
    Collection.direct_entries(
      refresh,
      Collection.direct_paths(@transition_application_keys),
      &transition_application_entries/2
    ) ++
      Collection.result_artifact_entries(
        refresh,
        source_result_artifacts_fun,
        fn report, _artifact -> report end,
        [:artifact, "timeline_transition_application_report"],
        &transition_application_entries/2
      )
  end

  defp transition_application_entries(path, value) do
    TimelineTransitionApplicationCollection.timeline_diff_entries(path, value, &row/1)
  end

  defp entries(path, value) do
    Collection.entries(path, value, fn entry_path, entry_value ->
      entry_value = encode(entry_value)

      cond do
        summary?(entry_value) -> {entry_path, report_from_summary(entry_value)}
        report?(entry_value) -> {entry_path, entry_value}
        true -> nil
      end
    end)
  end

  defp report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    source_summary_schema_contract =
      Map.get(report, "source_summary_schema_contract") ||
        Map.get(report, :source_summary_schema_contract)

    is_list(rows) and
      (schema_contract in [nil, "timeline_diff_report.v1", "timeline_diff_summary.v1"] or
         source_summary_schema_contract == "timeline_diff_summary.v1")
  end

  defp report?(_report), do: false

  defp summary?(%{} = summary) do
    review_rows = Map.get(summary, "review_rows") || Map.get(summary, :review_rows)
    model = Map.get(summary, "model") || Map.get(summary, :model)
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)

    is_list(review_rows) and
      (model == "artifact_only_timeline_diff_summary" or
         schema_contract in [nil, "timeline_diff_summary.v1"])
  end

  defp summary?(_summary), do: false

  defp report_from_summary(%{} = summary) do
    summary = encode(summary)

    summary
    |> Map.put("rows", Map.get(summary, "review_rows", []))
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  ## Operator review packages and cadence import manifests

  defp review_report(kind, path, container) do
    artifact = encode(container)
    rows = Collection.review_rows(artifact, kind, @review_types, &row/1)
    row_path = Map.fetch!(@review_row_paths, kind)

    embedded_path =
      embedded_path(
        rows,
        "#{path}.rows.source_timeline_diff",
        "#{path}.#{row_path}.source_timeline_application"
      )

    embedded_source =
      embedded_path(
        rows,
        "#{kind}.rows.source_timeline_diff",
        "#{kind}.#{row_path}.source_timeline_application"
      )

    Collection.rows_report(embedded_path, embedded_source, rows, artifact, fn
      path, source, rows, artifact ->
        {path, Collection.with_review_provenance(review_report_fields(source, rows), artifact)}
    end)
  end

  defp embedded_path(rows, default_path, application_path) do
    if Enum.any?(rows, &Map.has_key?(&1, "source_timeline_application")) do
      application_path
    else
      default_path
    end
  end

  defp review_report_fields(source, rows) do
    %{
      "schema_contract" => "timeline_diff_report.v1",
      "source" => source,
      "rows" => rows,
      "row_count" => length(rows),
      "diff_status_counts" => Collection.count_values(rows, "diff_status"),
      "duplicate_timeline_identity_count" =>
        Enum.count(
          rows,
          &TimelineTransitionApplicationCollection.duplicate_timeline_identity_row?/1
        ),
      "duplicate_timeline_identity_scope_counts" =>
        Collection.count_values(rows, "duplicate_timeline_identity_scope"),
      "required_operator_action_counts" =>
        Collection.count_values(rows, "required_operator_action")
    }
  end

  ## Review, import and transition application rows

  defp row(%{} = row) do
    source_application =
      row
      |> TimelineTransitionApplicationCollection.source_application()
      |> encode()

    embedded = embedded_timeline_diff(row, source_application)

    row
    |> Map.drop([
      "source_review_row",
      "source_timeline_application",
      "source_timeline_transition_application"
    ])
    |> Map.merge(embedded)
    |> Map.merge(Map.drop(source_application, ["source_timeline_diff"]))
    |> maybe_put_source_timeline_application(source_application)
    |> put_row_defaults(row)
    |> compact_map()
    |> require_diff_status()
  end

  defp row(_row), do: nil

  defp embedded_timeline_diff(row, source_application) do
    cond do
      is_map(row["source_timeline_diff"]) ->
        row["source_timeline_diff"]

      is_map(get_in(row, ["source_review_row", "source_timeline_diff"])) ->
        get_in(row, ["source_review_row", "source_timeline_diff"])

      is_map(source_application["source_timeline_diff"]) ->
        source_application["source_timeline_diff"]

      true ->
        %{}
    end
    |> case do
      %{} = diff -> encode(diff)
      _diff -> %{}
    end
  end

  defp maybe_put_source_timeline_application(row, application) when map_size(application) == 0,
    do: row

  defp maybe_put_source_timeline_application(row, application),
    do: Map.put(row, "source_timeline_application", application)

  defp put_row_defaults(row, source_row) do
    Enum.reduce(@row_defaults, row, fn field, row ->
      Map.put_new(row, field, source_row[field])
    end)
  end

  defp require_diff_status(%{} = diff_row) do
    if is_binary(Map.get(diff_row, "diff_status")), do: diff_row
  end

  defp require_diff_status(_diff_row), do: nil

  defp encode(value), do: Collection.encode(value, :lists)
end
