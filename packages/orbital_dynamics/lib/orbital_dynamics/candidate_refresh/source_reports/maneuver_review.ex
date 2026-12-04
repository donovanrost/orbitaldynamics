defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ManeuverReview do
  @moduledoc false

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @review_types {"maneuver_review", "review_maneuver"}

  @row_defaults [
    "scenario_id",
    "maneuver_type",
    "maneuver_success",
    "maneuver_result",
    "maneuver_success_factor",
    "maneuver_success_factor_source",
    "execution_uncertainty_status",
    "execution_uncertainty",
    "timing_3sigma_s",
    "delta_v_3sigma_km_s",
    "delta_v_3sigma_magnitude_km_s",
    "execution_uncertainty_source"
  ]

  def entries(path, value) do
    TimelineCollection.entries(path, value, &stringify_keys/1, &report?/1)
  end

  def review_entries(path, value, kind) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      review_report(entry_path, stringify_keys(entry_value), kind)
    end)
  end

  def report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "maneuver_review_report.v1"]
  end

  def report?(_report), do: false

  defp review_report(path, %{} = artifact, kind) do
    TimelineCollection.rows_report(
      "#{path}.rows.source_maneuver_review",
      "#{kind}.rows.source_maneuver_review",
      TimelineCollection.review_rows(
        artifact,
        kind,
        @review_types,
        &stringify_keys/1,
        &row_from_review_or_import_row/1
      ),
      artifact,
      &review_report_fields/2,
      &stringify_keys/1
    )
  end

  defp review_report_fields(source, rows) do
    %{
      "schema_contract" => "maneuver_review_report.v1",
      "model" => "preserved_maneuver_review_rows",
      "source" => source,
      "rows" => rows,
      "maneuver_count" => length(rows),
      "execution_uncertainty_declared_count" =>
        count_matching_rows(rows, "execution_uncertainty_status", "declared"),
      "execution_uncertainty_missing_count" =>
        count_matching_rows(rows, "execution_uncertainty_status", "missing"),
      "required_operator_action_counts" =>
        TimelineCollection.count_rows(rows, "required_operator_action")
    }
  end

  defp count_matching_rows(rows, field, value) do
    rows
    |> Enum.count(&(Map.get(&1, field) == value))
    |> case do
      0 -> nil
      count -> count
    end
  end

  defp row_from_review_or_import_row(%{} = row) do
    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded_maneuver_review(row))
    |> Map.put_new("maneuver_id", row["maneuver_id"] || row["subject_id"] || row["id"])
    |> put_row_defaults(row)
    |> compact_map()
    |> case do
      maneuver_review_row when is_map(maneuver_review_row) ->
        if OperationalFeedback.maneuver_review_feedback_key(maneuver_review_row) not in [nil, ""] do
          maneuver_review_row
        end

      _maneuver_review_row ->
        nil
    end
  end

  defp embedded_maneuver_review(row) do
    cond do
      is_map(row["source_maneuver_review"]) ->
        row["source_maneuver_review"]

      is_map(get_in(row, ["source_review_row", "source_maneuver_review"])) ->
        get_in(row, ["source_review_row", "source_maneuver_review"])

      true ->
        %{}
    end
    |> case do
      %{} = maneuver_review -> stringify_keys(maneuver_review)
      _maneuver_review -> %{}
    end
  end

  defp put_row_defaults(row, source_row) do
    Enum.reduce(@row_defaults, row, fn field, row ->
      Map.put_new(row, field, source_row[field])
    end)
  end

  defp stringify_keys(value), do: TimelineCollection.stringify_keys_preserving_lists(value)
end
