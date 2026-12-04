defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ResourceCollection do
  @moduledoc false

  # resource_projection_report.v1 and resource_filter_report.v1 reports: direct
  # and result artifact reports or summaries (resource_projection_flow_summary.v1
  # and resource filter summaries become reports), then reports rebuilt from
  # the resource review rows of operator review packages and cadence import
  # manifests.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, numeric_report_count: 2]

  import OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection,
    only: [
      field: 2,
      maybe_put: 3,
      normalized_token: 1,
      stringify_keys_preserving_lists: 1,
      trust_boundary: 1
    ]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @projection_keys [
    "source_resource_projection_report",
    "resource_projection_report",
    "source_resource_projection_flow_summary",
    "resource_projection_flow_summary"
  ]

  @filter_keys [
    "source_resource_filter_report",
    "resource_filter_report",
    "source_resource_filter_summary",
    "resource_filter_summary"
  ]

  @filter_artifact_fields [
    "source_resource_filter_summary",
    "resource_filter_summary",
    "source_resource_filter_report",
    "resource_filter_report"
  ]

  @pressure_fields [
    "resource_pressure_status",
    "resource_pressure_types",
    "resource_pressure_ground_station_ids_by_type",
    "resource_pressure_source_window_ids_by_type",
    "resource_pressure_station_calendar_entry_ids_by_type",
    "resource_pressure_station_calendar_provider_ids_by_type",
    "resource_pressure_station_calendar_provider_entry_ids_by_type"
  ]

  def resource_projection_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      @projection_keys,
      [:artifact | @projection_keys],
      &projection_entries/2,
      &projection_report?/1,
      operator_review: &projection_review_report(&1, &2, :operator_review),
      cadence_import: &projection_review_report(&1, &2, :cadence_import),
      direct_first: true
    )
  end

  def resource_filter_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      @filter_keys,
      [:artifact | @filter_artifact_fields],
      &filter_entries/2,
      &filter_report?/1,
      operator_review: &filter_review_report(&1, &2, :operator_review),
      cadence_import: &filter_review_report(&1, &2, :cadence_import),
      direct_first: true
    )
  end

  defp reports(
         refresh,
         source_result_artifacts_fun,
         inherit_result_artifact_trust_boundary_fun,
         direct_keys,
         artifact_fields,
         entries,
         report?,
         reviews
       ) do
    refresh
    |> ReportCollection.direct_reports(ReportCollection.direct_paths(direct_keys), entries)
    |> Kernel.++(
      ReportCollection.artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        artifact_fields,
        entries
      )
    )
    |> Kernel.++(
      ReportCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        reviews
      )
    )
    |> ReportCollection.collect(report?)
  end

  defp review_rows(package, :operator_review, review_type, _import_action) do
    package
    |> Map.get("rows", [])
    |> Enum.map(&stringify_keys_preserving_lists/1)
    |> Enum.filter(&(&1["review_type"] == review_type))
  end

  defp review_rows(manifest, :cadence_import, review_type, import_action) do
    manifest
    |> Map.get("rows", [])
    |> Enum.map(&stringify_keys_preserving_lists/1)
    |> Enum.filter(fn row ->
      row["source_review_type"] == review_type or row["import_action"] == import_action
    end)
  end

  defp embedded_row(row, key) do
    embedded =
      cond do
        is_map(row[key]) -> row[key]
        is_map(get_in(row, ["source_review_row", key])) -> get_in(row, ["source_review_row", key])
        true -> %{}
      end

    case embedded do
      %{} = embedded -> stringify_keys_preserving_lists(embedded)
      _embedded -> %{}
    end
  end

  defp review_source(:operator_review, rows_key), do: "operator_review_package.rows.#{rows_key}"
  defp review_source(:cadence_import, rows_key), do: "cadence_import_manifest.rows.#{rows_key}"

  defp token_counts(rows, field) do
    rows
    |> Enum.map(&normalized_token(Map.get(&1, field)))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  # -- resource projection ----------------------------------------------------

  defp projection_report?(%{} = report) do
    rows = field(report, :projected_resources)
    schema_contract = field(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "resource_projection_report.v1"]
  end

  defp projection_report?(_report), do: false

  defp flow_summary?(%{} = report) do
    rows = field(report, :projected_resources)
    schema_contract = field(report, :schema_contract)

    is_list(rows) and schema_contract == "resource_projection_flow_summary.v1"
  end

  defp flow_summary?(_report), do: false

  defp projection_entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = stringify_keys_preserving_lists(entry_value)

      cond do
        projection_report?(report) -> {entry_path, report}
        flow_summary?(report) -> {entry_path, report_from_flow_summary(report)}
        true -> nil
      end
    end)
  end

  defp report_from_flow_summary(%{} = summary) do
    summary = stringify_keys_preserving_lists(summary)
    activity_resource_flow = Map.get(summary, "activity_resource_flow", [])

    projected_resources =
      summary
      |> Map.get("projected_resources", [])
      |> enrich_projected_resources(activity_resource_flow)

    invalid_activity_inputs = Map.get(summary, "invalid_activity_inputs", [])
    invalid_resource_summary_inputs = Map.get(summary, "invalid_resource_summary_inputs", [])

    %{
      "schema_contract" => "resource_projection_report.v1",
      "source_artifact_type" => "resource_projection_flow_summary.v1",
      "source_flow_summary_model" => Map.get(summary, "model"),
      "projected_resources" => projected_resources,
      "invalid_activity_inputs" => invalid_activity_inputs,
      "invalid_resource_summary_inputs" => invalid_resource_summary_inputs,
      "projected_resource_count" =>
        flow_summary_count(summary, "projected_resource_count", projected_resources),
      "invalid_activity_input_count" =>
        flow_summary_count(summary, "invalid_activity_input_count", invalid_activity_inputs),
      "invalid_resource_summary_input_count" =>
        flow_summary_count(
          summary,
          "invalid_resource_summary_input_count",
          invalid_resource_summary_inputs
        ),
      "activity_resource_flow" => activity_resource_flow,
      "model_limits" => Map.get(summary, "model_limits"),
      "assumptions" => Map.get(summary, "assumptions"),
      "provenance" => Map.get(summary, "provenance"),
      "trust_boundary" => Map.get(summary, "trust_boundary")
    }
    |> Map.merge(Map.new(@pressure_fields, &{&1, Map.get(summary, &1)}))
    |> compact_map()
  end

  defp flow_summary_count(summary, field, rows) when is_list(rows) do
    case numeric_report_count(summary, field) do
      0 -> length(rows)
      count -> count
    end
  end

  # Projected resources gain the station and source window of the flow row
  # behind their first resource pressure.
  defp enrich_projected_resources(projected_resources, flow_rows)
       when is_list(projected_resources) and is_list(flow_rows) do
    flow_rows = Enum.map(flow_rows, &stringify_keys_preserving_lists/1)

    Enum.map(projected_resources, fn row ->
      row = stringify_keys_preserving_lists(row)

      case pressure_flow_row(row, flow_rows) do
        nil ->
          row

        %{} = flow_row ->
          row
          |> Map.put_new("first_resource_pressure_ground_station_id", station_id(flow_row))
          |> Map.put_new("source_window_id", flow_row["source_window_id"])
          |> Map.put_new("source_window_type", flow_row["source_window_type"])
          |> Map.put_new("source_window", flow_row["source_window"])
          |> compact_map()
      end
    end)
  end

  defp enrich_projected_resources(projected_resources, _flow_rows), do: projected_resources

  defp pressure_flow_row(row, flow_rows) do
    activity_id = row["first_resource_pressure_activity_id"]

    Enum.find(flow_rows, fn flow_row ->
      (activity_id not in [nil, ""] and flow_row["activity_id"] == activity_id) or
        positive_number?(flow_row["downlink_shortfall_mb"])
    end)
  end

  defp positive_number?(value), do: is_number(value) and value > 0.0

  defp station_id(flow_row) do
    ValueEncoding.stable_id_or_nil(
      flow_row["ground_station_id"] ||
        flow_row["station_id"] ||
        source_window_station_id(flow_row)
    )
  end

  defp source_window_station_id(flow_row) when is_map(flow_row) do
    case Map.get(flow_row, "source_window") do
      %{} = source_window ->
        source_window = stringify_keys_preserving_lists(source_window)
        Enum.find_value(["ground_station_id", "station_id", "id"], &Map.get(source_window, &1))

      _source_window ->
        nil
    end
  end

  defp projection_review_report(path, package, review) do
    package = stringify_keys_preserving_lists(package)
    rows_key = "source_resource_projection"

    rows =
      package
      |> review_rows(review, "resource_projection_review", "review_resource_projection")
      |> Enum.map(&projection_row/1)
      |> Enum.reject(&is_nil/1)

    projection_report_from_rows(
      "#{path}.rows.#{rows_key}",
      review_source(review, rows_key),
      rows,
      package
    )
  end

  defp projection_row(%{} = row) do
    embedded = embedded_row(row, "source_resource_projection")

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> Map.put_new("spacecraft_id", row["spacecraft_id"] || row["subject_id"])
    |> Map.put_new("resource_pressure_status", row["resource_pressure_status"])
    |> Map.put_new("resource_pressure_types", row["resource_pressure_types"])
    |> Map.put_new("projected_downlink_shortfall_mb", row["projected_downlink_shortfall_mb"])
    |> Map.put_new(
      "first_resource_pressure_ground_station_id",
      row["first_resource_pressure_ground_station_id"]
    )
    |> Map.put_new(
      "first_resource_pressure_activity_id",
      row["first_resource_pressure_activity_id"]
    )
    |> compact_map()
  end

  defp projection_row(_row), do: nil

  defp projection_report_from_rows(_path, _source, [], _artifact), do: nil

  defp projection_report_from_rows(path, source, rows, artifact) do
    {projected_resources, invalid_activity_inputs, invalid_resource_summary_inputs} =
      split_projection_rows(rows)

    report =
      %{
        "schema_contract" => "resource_projection_report.v1",
        "model" => "preserved_resource_projection_rows",
        "source" => source,
        "projected_resources" => projected_resources,
        "invalid_activity_inputs" => invalid_activity_inputs,
        "invalid_resource_summary_inputs" => invalid_resource_summary_inputs,
        "row_count" => length(rows),
        "projected_resource_count" => length(projected_resources),
        "invalid_activity_input_count" => length(invalid_activity_inputs),
        "invalid_resource_summary_input_count" => length(invalid_resource_summary_inputs),
        "invalid_activity_input_ids" => input_ids(invalid_activity_inputs, "activity_id"),
        "invalid_resource_summary_input_ids" =>
          input_ids(invalid_resource_summary_inputs, "resource_summary_id"),
        "resource_pressure_status_counts" =>
          token_counts(projected_resources, "resource_pressure_status")
      }
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put("trust_boundary", trust_boundary(stringify_keys_preserving_lists(artifact)))
      |> compact_map()

    {path, report}
  end

  defp split_projection_rows(rows) do
    rows
    |> Enum.map(&stringify_keys_preserving_lists/1)
    |> Enum.reduce({[], [], []}, fn row, {projected, invalid_activities, invalid_summaries} ->
      cond do
        invalid_projection_activity_row?(row) ->
          {projected, [row | invalid_activities], invalid_summaries}

        invalid_projection_summary_row?(row) ->
          {projected, invalid_activities, [row | invalid_summaries]}

        true ->
          {[row | projected], invalid_activities, invalid_summaries}
      end
    end)
    |> then(fn {projected, invalid_activities, invalid_summaries} ->
      {Enum.reverse(projected), Enum.reverse(invalid_activities), Enum.reverse(invalid_summaries)}
    end)
  end

  defp invalid_projection_activity_row?(row) do
    row["invalid_activity_input"] == true or
      row["required_operator_action"] == "review_invalid_resource_projection_input" or
      row["action"] == "review_invalid_resource_projection_input"
  end

  defp invalid_projection_summary_row?(row) do
    row["invalid_resource_summary_input"] == true or
      row["required_operator_action"] == "review_invalid_resource_projection_summary" or
      row["action"] == "review_invalid_resource_projection_summary"
  end

  defp input_ids(inputs, primary_key),
    do: Enum.map(inputs, &(&1[primary_key] || &1["subject_id"]))

  # -- resource filter --------------------------------------------------------

  defp filter_report?(%{} = report) do
    rows = field(report, :suppressed_candidates)
    schema_contract = field(report, :schema_contract)
    source_summary_schema_contract = field(report, :source_summary_schema_contract)

    (is_list(rows) and schema_contract in [nil, "resource_filter_report.v1"]) or
      source_summary_schema_contract == "resource_filter_summary.v1"
  end

  defp filter_report?(_report), do: false

  defp filter_summary?(%{} = summary) do
    model = field(summary, :model)
    schema_contract = field(summary, :schema_contract)
    review_rows = field(summary, :review_rows)

    is_list(review_rows) and
      (model == "artifact_only_resource_filter_summary" or
         schema_contract == "resource_filter_summary.v1")
  end

  defp filter_summary?(_summary), do: false

  defp filter_entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = stringify_keys_preserving_lists(entry_value)

      cond do
        filter_summary?(report) ->
          {entry_path, SourceReportSummary.ResourceFilter.report_from_summary(report)}

        filter_report?(report) ->
          {entry_path, report}

        true ->
          nil
      end
    end)
  end

  defp filter_review_report(path, package, review) do
    package = stringify_keys_preserving_lists(package)
    rows_key = "source_resource_suppression"

    rows =
      package
      |> review_rows(review, "resource_suppression", "review_resource_suppression")
      |> Enum.map(&suppression_row/1)
      |> Enum.reject(&is_nil/1)

    filter_report_from_rows(
      "#{path}.rows.#{rows_key}",
      review_source(review, rows_key),
      rows,
      package
    )
  end

  defp suppression_row(%{} = row) do
    embedded = embedded_row(row, "source_resource_suppression")

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> Map.put_new("id", row["activity_id"] || row["subject_id"] || row["id"])
    |> Map.put_new("spacecraft_id", row["spacecraft_id"])
    |> Map.put_new("suppressed_reason", row["suppressed_reason"] || row["reason"])
    |> compact_map()
  end

  defp suppression_row(_row), do: nil

  defp filter_report_from_rows(_path, _source, [], _artifact), do: nil

  defp filter_report_from_rows(path, source, rows, artifact) do
    {suppressed_candidates, invalid_resource_summary_inputs} = split_suppression_rows(rows)

    report =
      %{
        "schema_contract" => "resource_filter_report.v1",
        "model" => "preserved_resource_suppression_rows",
        "source" => source,
        "suppressed_candidates" => suppressed_candidates,
        "invalid_resource_summary_inputs" => invalid_resource_summary_inputs,
        "suppressed_candidate_count" => length(suppressed_candidates),
        "invalid_resource_summary_input_count" => length(invalid_resource_summary_inputs),
        "invalid_resource_summary_input_ids" =>
          Enum.map(
            invalid_resource_summary_inputs,
            &(&1["resource_summary_id"] || &1["subject_id"])
          ),
        "suppressed_reason_counts" => token_counts(suppressed_candidates, "suppressed_reason")
      }
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put("trust_boundary", trust_boundary(stringify_keys_preserving_lists(artifact)))
      |> compact_map()

    {path, report}
  end

  defp split_suppression_rows(rows) do
    rows
    |> Enum.map(&stringify_keys_preserving_lists/1)
    |> Enum.reduce({[], []}, fn row, {suppressed, invalid_summaries} ->
      if invalid_suppression_summary_row?(row) do
        {suppressed, [row | invalid_summaries]}
      else
        {[row | suppressed], invalid_summaries}
      end
    end)
    |> then(fn {suppressed, invalid_summaries} ->
      {Enum.reverse(suppressed), Enum.reverse(invalid_summaries)}
    end)
  end

  defp invalid_suppression_summary_row?(row) do
    row["invalid_resource_summary_input"] == true or
      row["required_operator_action"] == "review_invalid_resource_filter_summary" or
      row["action"] == "review_invalid_resource_filter_summary"
  end
end
