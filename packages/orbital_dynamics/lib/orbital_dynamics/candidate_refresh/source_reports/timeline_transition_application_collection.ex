defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineTransitionApplicationCollection do
  @moduledoc false

  # timeline_transition_application_report.v1 reports and summaries (as
  # reports): direct reports then summaries, result artifacts themselves and
  # their nested summaries and reports, then reports rebuilt from the
  # applications timeline diff review rows embed. Values, review containers
  # and rows use the `:string_keys` encoding.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @report_keys [
    "source_timeline_transition_application_report",
    "timeline_transition_application_report"
  ]

  @summary_keys [
    "source_timeline_transition_application_summary",
    "timeline_transition_application_summary"
  ]

  @review_types {"timeline_diff_review", "review_timeline_diff"}

  # Where review rows embed the transition application, per review kind.
  @review_row_paths %{
    "operator_review_package" => "rows",
    "cadence_import_manifest" => "rows.source_review_row"
  }

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@report_keys) ++ Collection.direct_paths(@summary_keys),
      result_artifact: [:artifact_as_is | @summary_keys ++ @report_keys],
      entries: &entries/2,
      review: &review_report/3,
      review_build_order: :direct_first,
      report?: &report?/1
    )
  end

  # Timeline diff reports rebuilt from transition application reports' rows,
  # for the timeline diff collection.
  def timeline_diff_entries(path, value, row_builder) do
    Collection.entries(path, value, fn entry_path, entry_value ->
      timeline_diff_report(entry_path, encode(entry_value), row_builder)
    end)
  end

  def source_application(%{} = row) do
    cond do
      is_map(row["source_timeline_application"]) ->
        row["source_timeline_application"]

      is_map(row["source_timeline_transition_application"]) ->
        row["source_timeline_transition_application"]

      is_map(get_in(row, ["source_review_row", "source_timeline_application"])) ->
        get_in(row, ["source_review_row", "source_timeline_application"])

      is_map(get_in(row, ["source_review_row", "source_timeline_transition_application"])) ->
        get_in(row, ["source_review_row", "source_timeline_transition_application"])

      true ->
        %{}
    end
  end

  def duplicate_timeline_identity_row?(row) do
    row["timeline_identity_collision"] == true or
      row["duplicate_timeline_identity_scope"] in [
        "source",
        "replacement",
        "source_and_replacement"
      ]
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
    applications = Map.get(report, "applications") || Map.get(report, :applications)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    source_summary_schema_contract =
      Map.get(report, "source_summary_schema_contract") ||
        Map.get(report, :source_summary_schema_contract)

    is_list(applications) and
      (schema_contract in [
         nil,
         "timeline_transition_application_report.v1",
         "timeline_transition_application_summary.v1"
       ] or source_summary_schema_contract == "timeline_transition_application_summary.v1")
  end

  defp report?(_report), do: false

  defp summary?(%{} = summary) do
    review_applications =
      Map.get(summary, "review_applications") || Map.get(summary, :review_applications)

    model = Map.get(summary, "model") || Map.get(summary, :model)
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)

    is_list(review_applications) and
      (model == "artifact_only_timeline_transition_application_summary" or
         schema_contract in [nil, "timeline_transition_application_summary.v1"])
  end

  defp summary?(_summary), do: false

  defp report_from_summary(%{} = summary) do
    summary = encode(summary)

    summary
    |> Map.put("applications", Map.get(summary, "review_applications", []))
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  ## Operator review packages and cadence import manifests

  defp review_report(kind, path, container) do
    artifact = encode(container)
    review_rows = Collection.matching_review_rows(artifact, kind, @review_types, :string_keys)
    row_path = Map.fetch!(@review_row_paths, kind)

    applications =
      review_rows
      |> Enum.map(&source_application/1)
      |> Enum.map(&encode/1)
      |> Enum.reject(&(map_size(&1) == 0))

    application_path =
      review_application_path(
        review_rows,
        "#{path}.#{row_path}.source_timeline_application",
        "#{path}.#{row_path}.source_timeline_transition_application"
      )

    source =
      review_application_path(
        review_rows,
        "#{kind}.#{row_path}.source_timeline_application",
        "#{kind}.#{row_path}.source_timeline_transition_application"
      )

    Collection.rows_report(application_path, source, applications, artifact, fn
      path, source, applications, artifact ->
        {path,
         Collection.with_review_provenance(
           review_report_fields(source, applications),
           artifact,
           :string_keys
         )}
    end)
  end

  defp review_application_path(rows, application_path, transition_application_path) do
    if Enum.any?(rows, &transition_application_alias_row?/1) do
      transition_application_path
    else
      application_path
    end
  end

  defp transition_application_alias_row?(row) do
    is_map(row["source_timeline_transition_application"]) or
      is_map(get_in(row, ["source_review_row", "source_timeline_transition_application"]))
  end

  defp review_report_fields(source, applications) do
    %{
      "schema_contract" => "timeline_transition_application_report.v1",
      "model" => "preserved_timeline_transition_application_rows",
      "source" => source,
      "applications" => applications,
      "application_count" => length(applications)
    }
    |> Map.merge(application_counts(applications))
  end

  defp application_counts(applications) do
    %{
      "selected_activity_count" =>
        Enum.count(
          applications,
          &(is_map(&1["selected_activity"]) or &1["selected_activity_source"] not in [nil, ""])
        ),
      "review_required_count" =>
        Enum.count(applications, &(&1["requires_operator_review"] == true)),
      "preserved_source_count" =>
        Enum.count(applications, &(&1["application_status"] == "source_preserved_pending_review")),
      "recorded_replacement_count" =>
        Enum.count(applications, &(&1["application_status"] == "replacement_recorded")),
      "withheld_review_count" =>
        Enum.count(applications, &(&1["application_status"] == "operator_review_required")),
      "duplicate_timeline_identity_count" =>
        Enum.count(applications, &duplicate_timeline_identity_row?/1),
      "duplicate_source_timeline_identity_count" =>
        Enum.count(applications, &duplicate_identity_scope?(&1, "source")),
      "duplicate_replacement_timeline_identity_count" =>
        Enum.count(applications, &duplicate_identity_scope?(&1, "replacement")),
      "application_status_counts" => Collection.count_values(applications, "application_status"),
      "transition_decision_counts" =>
        Collection.count_values(applications, "transition_decision"),
      "required_operator_action_counts" =>
        Collection.count_values(applications, "required_operator_action"),
      "duplicate_timeline_identity_scope_counts" =>
        Collection.count_values(applications, "duplicate_timeline_identity_scope")
    }
  end

  defp duplicate_identity_scope?(row, scope) do
    case row["duplicate_timeline_identity_scope"] do
      ^scope -> true
      "source_and_replacement" when scope in ["source", "replacement"] -> true
      _scope -> false
    end
  end

  ## Timeline diff reports from application rows

  defp timeline_diff_report(path, %{} = report, row_builder) do
    rows =
      report
      |> Map.get("applications", [])
      |> Enum.map(&encode/1)
      |> Enum.map(row_builder)
      |> Enum.reject(&is_nil/1)

    Collection.rows_report(
      "#{path}.applications.source_timeline_diff",
      "timeline_transition_application_report.applications.source_timeline_diff",
      rows,
      report,
      fn path, source, rows, report ->
        {path,
         Collection.with_review_provenance(
           timeline_diff_report_fields(source, rows),
           report,
           :string_keys
         )}
      end
    )
  end

  defp timeline_diff_report_fields(source, rows) do
    %{
      "schema_contract" => "timeline_diff_report.v1",
      "model" => "preserved_timeline_diff_rows",
      "source" => source,
      "rows" => rows,
      "row_count" => length(rows),
      "diff_status_counts" => Collection.count_values(rows, "diff_status"),
      "required_operator_action_counts" =>
        Collection.count_values(rows, "required_operator_action")
    }
  end

  defp encode(value), do: Collection.encode(value, :string_keys)
end
