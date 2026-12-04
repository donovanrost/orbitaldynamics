defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineActivityPreconditionCollection do
  @moduledoc false

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      numeric_report_count: 2,
      sorted_string_values: 1,
      sum_report_count: 2
    ]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EmbeddedRowFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @summary_keys [
    "source_timeline_activity_precondition_summary",
    "timeline_activity_precondition_summary"
  ]

  @review_types {"timeline_activity_precondition_review", "review_timeline_precondition"}

  # Where review rows embed the precondition summary, per review kind.
  @review_row_paths %{
    "operator_review_package" => "rows.source_timeline_activity_precondition_summary",
    "cadence_import_manifest" =>
      "rows.source_review_row.source_timeline_activity_precondition_summary"
  }

  @row_defaults [
    "activity_id",
    "timeline_id",
    "activity_type",
    "precondition_status",
    "blocked_precondition_count",
    "review_precondition_count",
    "blocked_precondition_types",
    "review_precondition_types",
    "dependency_activity_ids",
    "dependency_timeline_ids",
    "exclusive_with_activity_ids",
    "exclusive_with_timeline_ids",
    "duplicate_dependency_activity_ids",
    "duplicate_dependency_timeline_ids",
    "duplicate_exclusivity_activity_ids",
    "duplicate_exclusivity_timeline_ids",
    "allow_overlap",
    "invalid_activity_input",
    "invalid_activity_input_reason",
    "invalid_activity_input_reasons"
  ]

  # The count and types fields review rows carry, per precondition status.
  @row_status_fields %{
    "blocked" => {"blocked_precondition_count", "blocked_precondition_types"},
    "review_required" => {"review_precondition_count", "review_precondition_types"}
  }

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> TimelineCollection.direct_entries(@summary_keys, &entries/2)
    |> Kernel.++(
      refresh
      |> source_result_artifacts_fun.()
      |> Enum.flat_map(fn {path, artifact} ->
        TimelineCollection.nested_entries(
          path,
          TimelineCollection.stringify_keys(artifact),
          @summary_keys,
          &entries/2,
          inherit_result_artifact_trust_boundary_fun
        )
      end)
    )
    |> Kernel.++(
      TimelineCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        &TimelineCollection.stringify_keys/1,
        &review_entries/3
      )
    )
    |> TimelineCollection.accepted_reports(&summary?/1, &TimelineCollection.stringify_keys/1)
  end

  defp entries(path, value) do
    TimelineCollection.entries(path, value, &stringify_keys/1, &summary?/1)
  end

  defp summary?(%{} = summary) do
    model = Map.get(summary, "model") || Map.get(summary, :model)
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)
    preconditions = Map.get(summary, "preconditions") || Map.get(summary, :preconditions)

    is_list(preconditions) and
      (model == "artifact_only_timeline_activity_precondition_summary" or
         schema_contract in [nil, "timeline_activity_precondition_summary.v1"])
  end

  defp summary?(_summary), do: false

  ## Operator review packages and cadence import manifests

  defp review_entries(path, value, kind) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      review_summary(entry_path, entry_value, kind)
    end)
  end

  defp review_summary(path, artifact, kind) do
    artifact = stringify_keys(artifact)

    rows =
      TimelineCollection.review_rows(
        artifact,
        kind,
        @review_types,
        &stringify_keys/1,
        &summary_from_review_or_import_row/1
      )

    row_path = Map.fetch!(@review_row_paths, kind)

    EmbeddedRowFallbacks.from_rows(
      "#{path}.#{row_path}",
      "#{kind}.#{row_path}",
      rows,
      artifact,
      fn path, source, rows, artifact -> {path, summary(source, rows, artifact)} end
    )
  end

  defp summary_from_review_or_import_row(%{} = row) do
    embedded = embedded_summary(row)

    row
    |> Map.drop(["source_review_row", "source_timeline_activity_precondition_summary"])
    |> Map.merge(embedded)
    |> Map.put_new("schema_contract", "timeline_activity_precondition_summary.v1")
    |> Map.put_new("model", "artifact_only_timeline_activity_precondition_summary")
    |> put_row_defaults(row)
    |> Map.put_new("preconditions", Map.get(embedded, "preconditions", []))
    |> compact_map()
    |> case do
      summary when is_map(summary) -> if summary?(summary), do: summary
      _summary -> nil
    end
  end

  defp embedded_summary(row) do
    cond do
      is_map(row["source_timeline_activity_precondition_summary"]) ->
        row["source_timeline_activity_precondition_summary"]

      is_map(get_in(row, ["source_review_row", "source_timeline_activity_precondition_summary"])) ->
        get_in(row, ["source_review_row", "source_timeline_activity_precondition_summary"])

      true ->
        %{}
    end
    |> stringify_keys()
  end

  defp put_row_defaults(row, source_row) do
    Enum.reduce(@row_defaults, row, fn field, row ->
      Map.put_new(row, field, source_row[field])
    end)
  end

  ## Summaries rebuilt from review rows

  defp summary(source, rows, artifact) do
    %{
      "schema_contract" => "timeline_activity_precondition_summary.v1",
      "model" => "artifact_only_timeline_activity_precondition_summary",
      "source" => source,
      "source_artifact_type" => Map.get(artifact, "source_artifact_type"),
      "source_artifact_id" => Map.get(artifact, "source_artifact_id")
    }
    |> Map.merge(precondition_fields(rows))
    |> Map.merge(row_fields(rows, artifact))
    |> compact_map()
  end

  # Counts and types come from the embedded preconditions when there are any,
  # otherwise from the rows' own summary fields.
  defp precondition_fields(rows) do
    preconditions =
      rows
      |> Enum.flat_map(&(Map.get(&1, "preconditions") || []))
      |> Enum.filter(&is_map/1)

    precondition_rows =
      preconditions
      |> Enum.filter(&is_map/1)
      |> Enum.map(&stringify_keys/1)

    %{
      "precondition_status" => precondition_status(rows, precondition_rows),
      "blocked_precondition_count" => precondition_count(rows, precondition_rows, "blocked"),
      "review_precondition_count" =>
        precondition_count(rows, precondition_rows, "review_required"),
      "blocked_precondition_types" => precondition_types(rows, precondition_rows, "blocked"),
      "review_precondition_types" =>
        precondition_types(rows, precondition_rows, "review_required"),
      "preconditions" => preconditions
    }
  end

  defp precondition_status(rows, []) do
    cond do
      Enum.any?(rows, &(&1["precondition_status"] == "blocked")) -> "blocked"
      Enum.any?(rows, &(&1["precondition_status"] == "review_required")) -> "review_required"
      Enum.any?(rows, &(&1["invalid_activity_input"] == true)) -> "review_required"
      true -> "clear"
    end
  end

  defp precondition_status(_rows, precondition_rows) do
    cond do
      Enum.any?(precondition_rows, &(&1["status"] == "blocked")) -> "blocked"
      Enum.any?(precondition_rows, &(&1["status"] == "review_required")) -> "review_required"
      true -> "clear"
    end
  end

  defp precondition_count(rows, [], status) do
    {count_field, _types_field} = Map.fetch!(@row_status_fields, status)
    sum_report_count(rows, &numeric_report_count(&1, count_field))
  end

  defp precondition_count(_rows, precondition_rows, status) do
    Enum.count(precondition_rows, &(&1["status"] == status))
  end

  defp precondition_types(rows, [], status) do
    {_count_field, types_field} = Map.fetch!(@row_status_fields, status)

    rows
    |> Enum.flat_map(&Map.get(&1, types_field, []))
    |> sorted_string_values()
  end

  defp precondition_types(_rows, precondition_rows, status) do
    precondition_rows
    |> Enum.filter(&(&1["status"] == status))
    |> Enum.map(&Map.get(&1, "type"))
    |> sorted_string_values()
  end

  defp row_fields(rows, artifact) do
    %{
      "activity_id" => unique_row_value(rows, "activity_id"),
      "timeline_id" => unique_row_value(rows, "timeline_id"),
      "dependency_activity_ids" => sorted_row_values(rows, "dependency_activity_ids"),
      "dependency_timeline_ids" => sorted_row_values(rows, "dependency_timeline_ids"),
      "exclusive_with_activity_ids" => sorted_row_values(rows, "exclusive_with_activity_ids"),
      "exclusive_with_timeline_ids" => sorted_row_values(rows, "exclusive_with_timeline_ids"),
      "duplicate_dependency_activity_ids" =>
        sorted_row_values(rows, "duplicate_dependency_activity_ids"),
      "duplicate_dependency_timeline_ids" =>
        sorted_row_values(rows, "duplicate_dependency_timeline_ids"),
      "duplicate_exclusivity_activity_ids" =>
        sorted_row_values(rows, "duplicate_exclusivity_activity_ids"),
      "duplicate_exclusivity_timeline_ids" =>
        sorted_row_values(rows, "duplicate_exclusivity_timeline_ids"),
      "allow_overlap" => if(Enum.any?(rows, &(&1["allow_overlap"] == true)), do: true),
      "invalid_activity_input" => Enum.any?(rows, &(&1["invalid_activity_input"] == true)),
      "invalid_activity_input_count" => Enum.count(rows, &(&1["invalid_activity_input"] == true)),
      "invalid_activity_input_reasons" => invalid_activity_input_reasons(rows),
      "provenance" => Map.get(artifact, "provenance"),
      "trust_boundary" => TimelineCollection.trust_boundary(artifact, &stringify_keys/1)
    }
  end

  defp unique_row_value(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> sorted_string_values()
    |> case do
      [value] -> value
      _values -> nil
    end
  end

  defp sorted_row_values(rows, field) do
    rows
    |> Enum.flat_map(&Map.get(&1, field, []))
    |> sorted_string_values()
  end

  defp invalid_activity_input_reasons(rows) do
    rows
    |> Enum.flat_map(fn %{} = summary ->
      List.wrap(Map.get(summary, "invalid_activity_input_reasons")) ++
        List.wrap(Map.get(summary, "invalid_activity_input_reason"))
    end)
    |> sorted_string_values()
  end

  defp stringify_keys(value), do: TimelineCollection.stringify_keys_preserving_lists(value)
end
