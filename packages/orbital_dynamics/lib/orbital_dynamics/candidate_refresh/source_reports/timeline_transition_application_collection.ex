defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineTransitionApplicationCollection do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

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

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    (TimelineCollection.direct_sources(refresh, @report_keys) ++
       TimelineCollection.direct_sources(refresh, @summary_keys))
    |> TimelineCollection.flat_map_entries(&entries/2)
    |> Kernel.++(
      result_artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) ++
        TimelineCollection.review_reports(
          refresh,
          source_result_artifacts_fun,
          inherit_result_artifact_trust_boundary_fun,
          &TimelineCollection.stringify_keys/1,
          &review_entries/3
        )
    )
    |> TimelineCollection.accepted_reports(&report?/1, &TimelineCollection.stringify_keys/1)
  end

  # Timeline diff reports rebuilt from transition application reports' rows,
  # for the timeline diff collection.
  def timeline_diff_entries(path, value, row_builder) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      timeline_diff_report(entry_path, stringify_keys(entry_value), row_builder)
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

  defp result_artifact_reports(refresh, source_result_artifacts_fun, inherit_fun) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      TimelineCollection.nested_entries(
        path,
        TimelineCollection.stringify_keys(artifact),
        @summary_keys ++ @report_keys,
        &entries/2,
        inherit_fun
      )
    end)
  end

  defp entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      entry_value = stringify_keys(entry_value)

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
    summary = stringify_keys(summary)

    summary
    |> Map.put("applications", Map.get(summary, "review_applications", []))
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  ## Operator review packages and cadence import manifests

  defp review_entries(path, value, kind) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      review_report(entry_path, stringify_keys(entry_value), kind)
    end)
  end

  defp review_report(path, %{} = artifact, kind) do
    review_rows =
      TimelineCollection.matching_review_rows(
        artifact,
        kind,
        @review_types,
        &stringify_keys/1
      )

    row_path = Map.fetch!(@review_row_paths, kind)

    applications =
      review_rows
      |> Enum.map(&source_application/1)
      |> Enum.map(&stringify_keys/1)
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

    TimelineCollection.rows_report(
      application_path,
      source,
      applications,
      artifact,
      &review_report_fields/2,
      &stringify_keys/1
    )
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
        Enum.count(applications, &TimelineCollection.duplicate_timeline_identity_row?/1),
      "duplicate_source_timeline_identity_count" =>
        Enum.count(applications, &duplicate_identity_scope?(&1, "source")),
      "duplicate_replacement_timeline_identity_count" =>
        Enum.count(applications, &duplicate_identity_scope?(&1, "replacement")),
      "application_status_counts" =>
        TimelineCollection.count_rows(applications, "application_status"),
      "transition_decision_counts" =>
        TimelineCollection.count_rows(applications, "transition_decision"),
      "required_operator_action_counts" =>
        TimelineCollection.count_rows(applications, "required_operator_action"),
      "duplicate_timeline_identity_scope_counts" =>
        TimelineCollection.count_rows(applications, "duplicate_timeline_identity_scope")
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
      |> Enum.map(&stringify_keys/1)
      |> Enum.map(row_builder)
      |> Enum.reject(&is_nil/1)

    TimelineCollection.rows_report(
      "#{path}.applications.source_timeline_diff",
      "timeline_transition_application_report.applications.source_timeline_diff",
      rows,
      report,
      &timeline_diff_report_fields/2,
      &stringify_keys/1
    )
  end

  defp timeline_diff_report_fields(source, rows) do
    %{
      "schema_contract" => "timeline_diff_report.v1",
      "model" => "preserved_timeline_diff_rows",
      "source" => source,
      "rows" => rows,
      "row_count" => length(rows),
      "diff_status_counts" => TimelineCollection.count_rows(rows, "diff_status"),
      "required_operator_action_counts" =>
        TimelineCollection.count_rows(rows, "required_operator_action")
    }
  end

  defp stringify_keys(value), do: TimelineCollection.stringify_keys_with_string_keys(value)
end
