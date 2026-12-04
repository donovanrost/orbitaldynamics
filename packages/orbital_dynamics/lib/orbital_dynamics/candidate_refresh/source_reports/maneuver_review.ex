defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ManeuverReview do
  @moduledoc false

  # maneuver_review_report.v1 reports: direct and result artifact reports, then
  # reports rebuilt from the maneuver review rows of operator review packages
  # and cadence import manifests.

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @keys ["source_maneuver_review_report", "maneuver_review_report"]
  @review {"maneuver_review", "review_maneuver", "source_maneuver_review"}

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

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@keys),
      result_artifact: [:artifact | @keys],
      entries: :lists,
      review: &review_report/3,
      review_build_order: :direct_first,
      report?: &report?/1
    )
  end

  defp report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "maneuver_review_report.v1"]
  end

  defp report?(_report), do: false

  defp review_report(kind, path, container),
    do: Collection.review_report(kind, path, container, @review, &row/1, &report/4)

  defp row(row) do
    row
    |> Collection.review_row(
      ["source_maneuver_review"],
      [{"maneuver_id", row["maneuver_id"] || row["subject_id"] || row["id"]}] ++
        Enum.map(@row_defaults, &{&1, row[&1]})
    )
    |> then(&if(OperationalFeedback.maneuver_review_feedback_key(&1) not in [nil, ""], do: &1))
  end

  defp report(path, source, rows, container) do
    report =
      Collection.with_review_provenance(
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
            Collection.count_values(rows, "required_operator_action")
        },
        container
      )

    {path, report}
  end

  defp count_matching_rows(rows, field, value) do
    rows
    |> Enum.count(&(Map.get(&1, field) == value))
    |> case do
      0 -> nil
      count -> count
    end
  end
end
