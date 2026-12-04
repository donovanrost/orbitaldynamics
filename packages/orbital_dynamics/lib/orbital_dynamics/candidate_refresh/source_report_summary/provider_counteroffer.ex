defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ProviderCounteroffer do
  @moduledoc false
  # Summarizes the `provider_counteroffer_report.v1` inputs of a candidate refresh: the
  # counteroffer rows of every report, then what the import readiness, plan impact and
  # review summaries among them add.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_values: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      normalize_trust_boundaries: 1,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  @import_readiness_model "artifact_only_provider_counteroffer_import_readiness_summary"
  @plan_impact_model "artifact_only_provider_counteroffer_plan_impact_summary"
  @review_model "artifact_only_provider_counteroffer_review_summary"

  @lock_deadline_status "provider_counteroffer_lock_deadline_status"

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed input
  # raises the same error as before. Summary fields that are present replace the row
  # fields of the same name.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source_fields(sources, reports)
    |> Map.merge(row_count_fields(reports))
    |> Map.merge(measurement_fields(reports))
    |> Map.merge(import_readiness_fields(summaries(reports, @import_readiness_model)))
    |> Map.merge(plan_impact_fields(summaries(reports, @plan_impact_model)))
    |> Map.merge(review_fields(summaries(reports, @review_model)))
    |> compact_map()
  end

  defp source_fields(sources, reports) do
    contract = contract(reports)
    trust_boundaries = trust_boundaries(reports)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract,
      "count" => length(sources),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }
  end

  defp contract(reports) do
    reports
    |> Enum.map(fn report ->
      Map.get(report, "source_summary_schema_contract") || Map.get(report, "schema_contract")
    end)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "provider_counteroffer_report.v1"
    end
  end

  defp trust_boundaries(reports) do
    reports
    |> source_report_trust_boundaries()
    |> Kernel.++(Enum.flat_map(reports, &Report.trust_boundaries/1))
    |> normalize_trust_boundaries()
  end

  ## Row fields

  defp row_count_fields(reports) do
    %{
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "reviewable_count" => sum_report_count(reports, &Report.reviewable_count/1),
      "counteroffer_status_counts" =>
        merge_report_counts(reports, "counteroffer_status_counts", "provider_counteroffer_status"),
      "required_operator_action_counts" =>
        merge_report_counts(
          reports,
          "required_operator_action_counts",
          "required_operator_action"
        ),
      "counteroffer_lock_deadline_status_counts" => lock_deadline_status_counts(reports),
      "counteroffer_ids_by_lock_deadline_status" => ids_by_lock_deadline_status(reports),
      "review_counteroffer_ids" => sorted_ids(reports, "review_counteroffer_ids")
    }
  end

  defp measurement_fields(reports) do
    timing_delta_count = fn field ->
      sum_report_count(reports, &Report.timing_delta_count(&1, field))
    end

    %{
      "counteroffer_cost_delta_count" => sum_report_count(reports, &Report.cost_delta_count/1),
      "counteroffer_cost_delta_total" =>
        reports |> Enum.map(&Report.cost_delta_total/1) |> Enum.sum(),
      "counteroffer_timing_shift_count" =>
        sum_report_count(reports, &Report.timing_shift_count/1),
      "counteroffer_start_delta_count" =>
        timing_delta_count.("provider_counteroffer_start_delta_s"),
      "counteroffer_end_delta_count" => timing_delta_count.("provider_counteroffer_end_delta_s"),
      "counteroffer_duration_delta_count" =>
        timing_delta_count.("provider_counteroffer_duration_delta_s"),
      "counteroffer_lock_deadline_count" =>
        sum_report_count(reports, &Report.lock_deadline_count/1),
      "earliest_counteroffer_lock_deadline_s" =>
        reports
        |> Enum.flat_map(&Report.lock_deadline_values/1)
        |> Enum.reject(&is_nil/1)
        |> Enum.min(fn -> nil end)
    }
  end

  defp merge_report_counts(reports, counts_field, row_field) do
    reports
    |> Enum.map(&Report.counts_by_field(&1, counts_field, row_field))
    |> merge_count_maps()
  end

  ## Summary fields

  defp summaries(reports, model),
    do: Enum.filter(reports, &(Map.get(&1, "source_summary_model") == model))

  defp import_readiness_fields(summaries) do
    %{
      "import_readiness_summary_count" => length(summaries),
      "import_readiness_status_counts" =>
        counts_or_value(summaries, "import_readiness_status_counts", "import_readiness_status"),
      "import_classification_counts" =>
        counts_or_value(summaries, "import_classification_counts", "import_classification"),
      "provider_counteroffer_import_status_counts" =>
        merge_counts(summaries, "provider_counteroffer_import_status_counts"),
      "counteroffer_lock_deadline_status_counts" => lock_deadline_status_counts(summaries),
      "counteroffer_ids_by_import_status" =>
        merge_ids(summaries, "counteroffer_ids_by_import_status"),
      "counteroffer_ids_by_required_import_action" =>
        merge_ids(summaries, "counteroffer_ids_by_required_import_action"),
      "counteroffer_ids_by_lock_deadline_status" => ids_by_lock_deadline_status(summaries),
      "review_counteroffer_ids" => sorted_ids(summaries, "review_counteroffer_ids"),
      "no_import_required_counteroffer_ids" =>
        sorted_ids(summaries, "no_import_required_counteroffer_ids")
    }
    |> reject_empty_fields()
  end

  defp plan_impact_fields(summaries) do
    %{
      "plan_impact_summary_count" => length(summaries),
      "plan_impact_status_counts" => value_counts(summaries, "plan_impact_status"),
      "affected_station_calendar_entry_ids" =>
        sorted_ids(summaries, "affected_station_calendar_entry_ids"),
      "affected_provider_entry_ids" => sorted_ids(summaries, "affected_provider_entry_ids"),
      "impact_counteroffer_ids" => sorted_ids(summaries, "impact_counteroffer_ids"),
      "timing_shift_counteroffer_ids" => sorted_ids(summaries, "timing_shift_counteroffer_ids"),
      "cost_delta_counteroffer_ids" => sorted_ids(summaries, "cost_delta_counteroffer_ids")
    }
    |> reject_empty_fields()
  end

  defp review_fields(summaries) do
    %{
      "review_summary_count" => length(summaries),
      "counteroffer_review_status_counts" =>
        value_counts(summaries, "counteroffer_review_status"),
      "counteroffer_negotiation_state_counts" =>
        merge_counts(summaries, "counteroffer_negotiation_state_counts"),
      "counteroffer_lock_deadline_status_counts" => lock_deadline_status_counts(summaries),
      "counteroffer_ids_by_lock_deadline_status" => ids_by_lock_deadline_status(summaries),
      "review_counteroffer_ids" => sorted_ids(summaries, "review_counteroffer_ids")
    }
    |> reject_empty_fields()
  end

  defp reject_empty_fields(fields) do
    fields
    |> Enum.reject(fn
      {_key, nil} -> true
      {_key, 0} -> true
      {_key, []} -> true
      {_key, map} when map == %{} -> true
      _entry -> false
    end)
    |> Map.new()
  end

  ## Shared by row and summary fields

  # The report's own lock deadline status counts, or else those of its rows.
  defp lock_deadline_status_counts(reports) do
    reports
    |> Enum.map(fn report ->
      Map.get(report, "counteroffer_lock_deadline_status_counts") ||
        Report.counts_by_field(
          report,
          "counteroffer_lock_deadline_status_counts",
          @lock_deadline_status
        )
    end)
    |> merge_count_maps()
  end

  defp ids_by_lock_deadline_status(reports) do
    reports
    |> Enum.map(fn report ->
      Map.get(report, "counteroffer_ids_by_lock_deadline_status") ||
        Report.ids_by_field(report, @lock_deadline_status)
    end)
    |> merge_string_list_maps()
  end

  # The summary's count map, or else a count of its single value.
  defp counts_or_value(summaries, counts_field, value_field) do
    summaries
    |> Enum.map(&(Map.get(&1, counts_field) || count_values([Map.get(&1, value_field)])))
    |> merge_count_maps()
  end

  defp merge_counts(summaries, field),
    do: summaries |> Enum.map(&Map.get(&1, field, %{})) |> merge_count_maps()

  defp merge_ids(summaries, field),
    do: summaries |> Enum.map(&Map.get(&1, field, %{})) |> merge_string_list_maps()

  defp value_counts(summaries, field),
    do: summaries |> Enum.map(&Map.get(&1, field)) |> count_values()

  defp sorted_ids(reports, field),
    do: reports |> Enum.flat_map(&Map.get(&1, field, [])) |> sorted_string_values()
end
