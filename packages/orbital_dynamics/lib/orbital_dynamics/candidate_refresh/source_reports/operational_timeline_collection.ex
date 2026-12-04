defmodule OrbitalDynamics.CandidateRefresh.SourceReports.OperationalTimelineCollection do
  @moduledoc false

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @report_keys ["source_operational_timeline_report", "operational_timeline_report"]

  @review_types {"operational_timeline_review", "review_operational_timeline"}

  @row_defaults [
    "activity_type",
    "operational_kind",
    "direction",
    "ground_station_id",
    "target_id",
    "contact_success_factor",
    "command_success_factor",
    "maneuver_success_factor",
    "observation_success_factor",
    "throughput_completion_fraction"
  ]

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> TimelineCollection.direct_sources(@report_keys)
    |> TimelineCollection.reject_root_shadowed_mission_state_reports()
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
          &stringify_keys/1,
          &review_entries/3
        )
    )
    |> TimelineCollection.accepted_reports(&report?/1, &stringify_keys/1)
  end

  defp result_artifact_reports(refresh, source_result_artifacts_fun, inherit_fun) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      TimelineCollection.nested_entries(
        path,
        stringify_keys(artifact),
        @report_keys,
        &entries/2,
        inherit_fun
      )
    end)
  end

  defp entries(path, value) do
    TimelineCollection.entries(path, value, &stringify_keys/1, &report?/1)
  end

  defp report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "operational_timeline_report.v1"]
  end

  defp report?(_report), do: false

  ## Operator review packages and cadence import manifests

  defp review_entries(path, value, kind) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      review_report(entry_path, stringify_keys(entry_value), kind)
    end)
  end

  defp review_report(path, %{} = artifact, kind) do
    rows =
      TimelineCollection.review_rows(
        artifact,
        kind,
        @review_types,
        &stringify_keys/1,
        &row_from_review_or_import_row/1
      )

    TimelineCollection.rows_report(
      "#{path}.rows.source_operational_timeline",
      "#{kind}.rows.source_operational_timeline",
      rows,
      artifact,
      &review_report_fields/2,
      &stringify_keys/1
    )
  end

  defp review_report_fields(source, rows) do
    %{
      "schema_contract" => "operational_timeline_report.v1",
      "model" => "preserved_operational_timeline_rows",
      "source" => source,
      "rows" => rows,
      "row_count" => length(rows),
      "contact_count" =>
        Enum.count(rows, &OperationalFeedback.operational_timeline_contact_feedback_row?/1),
      "command_count" =>
        Enum.count(rows, &OperationalFeedback.operational_timeline_command_feedback_row?/1),
      "maneuver_count" =>
        Enum.count(rows, &OperationalFeedback.operational_timeline_maneuver_feedback_row?/1),
      "observation_count" =>
        Enum.count(rows, &OperationalFeedback.operational_timeline_observation_feedback_row?/1),
      "required_operator_action_counts" =>
        TimelineCollection.count_rows(rows, "required_operator_action")
    }
  end

  defp row_from_review_or_import_row(%{} = row) do
    embedded = embedded_operational_timeline(row)

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> Map.put_new("activity_id", row["activity_id"] || row["subject_id"])
    |> Map.put_new("timeline_id", row["timeline_id"] || row["subject_id"])
    |> put_row_defaults(row)
    |> Map.put_new(
      "activity_context",
      row["source_activity_context"] || row["import_activity_context"]
    )
    |> compact_map()
    |> case do
      timeline_row when is_map(timeline_row) ->
        if OperationalFeedback.operational_timeline_feedback_key(timeline_row) not in [nil, ""] do
          timeline_row
        end

      _timeline_row ->
        nil
    end
  end

  defp embedded_operational_timeline(row) do
    cond do
      is_map(row["source_operational_timeline"]) ->
        row["source_operational_timeline"]

      is_map(get_in(row, ["source_review_row", "source_operational_timeline"])) ->
        get_in(row, ["source_review_row", "source_operational_timeline"])

      true ->
        %{}
    end
    |> case do
      %{} = timeline_row -> stringify_keys(timeline_row)
      _timeline_row -> %{}
    end
  end

  defp put_row_defaults(row, source_row) do
    Enum.reduce(@row_defaults, row, fn field, row ->
      Map.put_new(row, field, source_row[field])
    end)
  end

  defp stringify_keys(value), do: TimelineCollection.stringify_keys_preserving_lists(value)
end
