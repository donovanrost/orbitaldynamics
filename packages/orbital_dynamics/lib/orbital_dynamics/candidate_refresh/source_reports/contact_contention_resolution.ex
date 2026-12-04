defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactContentionResolution do
  @moduledoc false

  # contact_contention_resolution_report.v1 reports: direct and result artifact
  # reports or resolution summaries, and the contact contention recommendation
  # rows of review packages and import manifests.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  @fields [
    "source_contact_contention_resolution_report",
    "contact_contention_resolution_report",
    "source_contact_contention_resolution_summary",
    "contact_contention_resolution_summary"
  ]
  @review {"contact_contention_recommendation", "review_contact_contention_resolution",
           "source_recommendation"}

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: @fields,
      result_artifact: [:artifact | @fields],
      review: &review_report/3,
      entries: &entries/2,
      report?: &report?/1
    )
  end

  def entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = Collection.stringify_keys(entry_value)

      cond do
        summary?(report) ->
          {entry_path,
           SourceReportSummary.ContactContentionResolution.report_from_summary(report)}

        report?(report) ->
          {entry_path, report}

        true ->
          nil
      end
    end)
  end

  def report?(%{} = report) do
    recommendations = Map.get(report, "recommendations") || Map.get(report, :recommendations)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    source_summary_schema_contract =
      Map.get(report, "source_summary_schema_contract") ||
        Map.get(report, :source_summary_schema_contract)

    (is_list(recommendations) and
       schema_contract in [nil, "contact_contention_resolution_report.v1"]) or
      source_summary_schema_contract == "contact_contention_resolution_summary.v1"
  end

  def report?(_report), do: false

  defp summary?(summary) do
    model = Map.get(summary, "model") || Map.get(summary, :model)
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)

    model == "artifact_only_contact_contention_resolution_summary" or
      schema_contract == "contact_contention_resolution_summary.v1"
  end

  defp review_report(artifact_key, path, container) do
    Collection.review_report(artifact_key, path, container, @review, &recommendation/1, &report/4)
  end

  defp recommendation(row) do
    Collection.review_row(row, ["source_recommendation"], [
      {"group_id", row["subject_id"]},
      {"selected_contact_id", row["selected_contact_id"]},
      {"deferred_contact_ids", row["deferred_contact_ids"]},
      {"review_status", row["review_status"] || row["approval_status"]}
    ])
  end

  defp report(path, source, recommendations, artifact) do
    report =
      Collection.report(
        %{
          "schema_contract" => "contact_contention_resolution_report.v1",
          "model" => "preserved_contact_contention_resolution_recommendations",
          "source" => source,
          "recommendations" => recommendations,
          "recommendation_count" => length(recommendations)
        },
        artifact
      )

    {path, report}
  end
end
