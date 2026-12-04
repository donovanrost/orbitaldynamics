defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ProviderCounteroffer do
  @moduledoc false

  # provider_counteroffer_report.v1 reports: direct and result artifact reports
  # or provider counteroffer summaries (see ProviderCounteroffer.Summaries),
  # then reports rebuilt from the provider counteroffer review rows of operator
  # review packages and cadence import manifests. Unlike the other families,
  # artifacts and collected reports keep keyword lists as lists.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection,
    only: [field: 2, maybe_put: 3, stringify_keys_preserving_lists: 1, trust_boundary: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ProviderCounteroffer.Summaries
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection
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

  def reports(refresh, source_result_artifacts_fun, inherit_result_artifact_trust_boundary_fun) do
    refresh
    |> ReportCollection.direct_reports(ReportCollection.direct_paths(@keys), &entries/2)
    |> Kernel.++(
      ReportCollection.artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        [:artifact | @keys],
        &entries/2,
        :lists
      )
    )
    |> Kernel.++(
      ReportCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        operator_review: &review_report(&1, &2, :operator_review),
        cadence_import: &review_report(&1, &2, :cadence_import),
        direct_first: true,
        keyword_lists: :lists
      )
    )
    |> ReportCollection.collect(&report?/1, :lists)
  end

  defp report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    rows = field(report, :rows)

    is_list(rows) and schema_contract in [nil, "provider_counteroffer_report.v1"]
  end

  defp report?(_report), do: false

  defp entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = stringify_keys_preserving_lists(entry_value)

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

  defp review_report(path, package, review) do
    package = stringify_keys_preserving_lists(package)

    rows =
      package
      |> Map.get("rows", [])
      |> Enum.map(&stringify_keys_preserving_lists/1)
      |> Enum.filter(&review_row?(&1, review))
      |> Enum.map(&row_from_review_row/1)
      |> Enum.reject(&is_nil/1)

    report_from_rows(
      "#{path}.rows.source_provider_counteroffer",
      review_source(review),
      rows,
      package
    )
  end

  defp review_row?(row, :operator_review),
    do: row["review_type"] == "provider_counteroffer_review"

  defp review_row?(row, :cadence_import) do
    row["source_review_type"] == "provider_counteroffer_review" or
      row["import_action"] == "review_provider_counteroffer"
  end

  defp review_source(:operator_review),
    do: "operator_review_package.rows.source_provider_counteroffer"

  defp review_source(:cadence_import),
    do: "cadence_import_manifest.rows.source_provider_counteroffer"

  defp row_from_review_row(%{} = row) do
    embedded =
      cond do
        is_map(row["source_provider_counteroffer"]) ->
          row["source_provider_counteroffer"]

        is_map(get_in(row, ["source_review_row", "source_provider_counteroffer"])) ->
          get_in(row, ["source_review_row", "source_provider_counteroffer"])

        true ->
          %{}
      end

    embedded =
      case embedded do
        %{} = provider_counteroffer -> stringify_keys_preserving_lists(provider_counteroffer)
        _provider_counteroffer -> %{}
      end

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> Map.put_new(
      "provider_counteroffer_id",
      row["provider_counteroffer_id"] || row["subject_id"]
    )
    |> Map.put_new(
      "provider_counteroffer_status",
      row["provider_counteroffer_status"] || row["status"]
    )
    |> Map.put_new("required_operator_action", required_action(row))
    |> Map.put_new("reviewable", reviewable?(row))
    |> compact_map()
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

  defp report_from_rows(_path, _source, [], _artifact), do: nil

  defp report_from_rows(path, source, rows, artifact) do
    report =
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
        "counteroffer_status_counts" => row_token_counts(rows, "provider_counteroffer_status"),
        "required_operator_action_counts" => row_token_counts(rows, "required_operator_action")
      }
      |> maybe_put("provenance", Map.get(artifact, "provenance"))
      |> maybe_put("trust_boundary", trust_boundary(stringify_keys_preserving_lists(artifact)))
      |> compact_map()

    {path, report}
  end

  # Variant kept from the review row reports: tokens are normalized after
  # stringify_keys rather than encode_value. The two only differ for structs,
  # which review rows (stringified on extraction) never hold.
  defp row_token_counts(rows, field) do
    rows
    |> Enum.map(&row_token(Map.get(&1, field)))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when map_size(counts) == 0 -> nil
      counts -> counts
    end
  end

  defp row_token(value) do
    case stringify_keys_preserving_lists(value) do
      nil ->
        nil

      value ->
        value
        |> String.trim()
        |> String.downcase()
        |> String.replace(~r/[\s-]+/, "_")
        |> String.trim("_")
    end
  end
end
