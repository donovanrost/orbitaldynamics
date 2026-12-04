defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ProviderCounteroffer do
  @moduledoc false

  # provider_counteroffer_report.v1 reports: direct and result artifact reports
  # or provider counteroffer summaries (see ProviderCounteroffer.Summaries),
  # then reports rebuilt from the provider counteroffer review rows of operator
  # review packages and cadence import manifests. Unlike the other families,
  # artifacts and collected reports keep keyword lists as lists.

  import OrbitalDynamics.CandidateRefresh.SourceReports.Collection, only: [field: 2]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ProviderCounteroffer.Summaries
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @keys [
    "source_provider_counteroffer_report",
    "provider_counteroffer_report",
    "source_provider_counteroffer_review_summary",
    "provider_counteroffer_review_summary",
    "source_provider_counteroffer_import_readiness_summary",
    "provider_counteroffer_import_readiness_summary",
    "source_provider_counteroffer_plan_impact_summary",
    "provider_counteroffer_plan_impact_summary"
  ]

  @review {"provider_counteroffer_review", "review_provider_counteroffer",
           "source_provider_counteroffer"}

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@keys),
      result_artifact: [:artifact | @keys],
      entries: &entries/2,
      review: &review_report/3,
      review_build_order: :direct_first,
      keyword_lists: :lists,
      report?: &report?/1
    )
  end

  defp report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    rows = field(report, :rows)

    is_list(rows) and schema_contract in [nil, "provider_counteroffer_report.v1"]
  end

  defp report?(_report), do: false

  defp entries(path, value) do
    Collection.entries(path, value, fn entry_path, entry_value ->
      report = Collection.encode(entry_value, :lists)

      if report?(report) do
        {entry_path, report}
      else
        case Summaries.report(report) do
          nil -> nil
          summary_report -> {entry_path, summary_report}
        end
      end
    end)
  end

  defp review_report(kind, path, container),
    do: Collection.review_report(kind, path, container, @review, &row/1, &report/4)

  defp row(row) do
    row
    |> Collection.review_row(["source_provider_counteroffer"], [
      {"provider_counteroffer_id", row["provider_counteroffer_id"] || row["subject_id"]},
      {"provider_counteroffer_status", row["provider_counteroffer_status"] || row["status"]},
      {"required_operator_action", required_action(row)},
      {"reviewable", reviewable?(row)}
    ])
    |> eligible_row()
  end

  defp eligible_row(row) when is_map(row) do
    if nonempty_binary?(row["provider_counteroffer_id"]) or
         row["required_operator_action"] == "review_provider_counteroffer" do
      row
    end
  end

  defp eligible_row(_row), do: nil

  defp required_action(row) do
    row["required_operator_action"] ||
      row["import_action"] ||
      row["source_review_action"] ||
      "review_provider_counteroffer"
  end

  defp reviewable?(%{"reviewable" => reviewable}) when is_boolean(reviewable), do: reviewable

  defp reviewable?(row) do
    row["review_type"] == "provider_counteroffer_review" or
      row["source_review_type"] == "provider_counteroffer_review" or
      required_action(row) == "review_provider_counteroffer"
  end

  defp nonempty_binary?(value), do: is_binary(value) and value != ""

  # Rows are review rows rebuilt from key-stringified rows, so they hold no
  # structs and normalized tokens are those of the stringified values.
  defp report(path, source, rows, package) do
    report =
      Collection.with_review_provenance(
        %{
          "schema_contract" => "provider_counteroffer_report.v1",
          "model" => "preserved_provider_counteroffer_rows",
          "source" => source,
          "rows" => rows,
          "counteroffer_count" => length(rows),
          "reviewable_count" => Enum.count(rows, & &1["reviewable"]),
          "counteroffer_cost_delta_count" =>
            Enum.count(rows, &is_number(&1["provider_counteroffer_cost_delta"])),
          "counteroffer_cost_delta_total" =>
            rows
            |> Enum.map(& &1["provider_counteroffer_cost_delta"])
            |> Enum.filter(&is_number/1)
            |> Enum.sum(),
          "counteroffer_lock_deadline_count" =>
            Enum.count(rows, &is_number(&1["provider_counteroffer_lock_deadline_s"])),
          "earliest_counteroffer_lock_deadline_s" =>
            rows
            |> Enum.map(&ValueEncoding.numeric_value(&1["provider_counteroffer_lock_deadline_s"]))
            |> Enum.reject(&is_nil/1)
            |> Enum.min(fn -> nil end),
          "counteroffer_status_counts" =>
            Collection.count_tokens(rows, "provider_counteroffer_status"),
          "required_operator_action_counts" =>
            Collection.count_tokens(rows, "required_operator_action")
        },
        package
      )

    {path, report}
  end
end
