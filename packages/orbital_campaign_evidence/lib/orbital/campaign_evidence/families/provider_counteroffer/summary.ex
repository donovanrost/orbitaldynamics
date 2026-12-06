defmodule Orbital.CampaignEvidence.Families.ProviderCounteroffer.Summary do
  @moduledoc """
  The summary declaration of the `provider_counteroffer_report.v2` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`): the counteroffer rows of every report, then what the import
  readiness, plan impact and review summaries among them add (each a `:subset` whose present
  fields replace the row fields of the same name). `__MODULE__.Report` reads one report.
  """

  alias __MODULE__.Report

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [count_values: 1]

  @import_readiness_model "artifact_only_provider_counteroffer_import_readiness_summary"
  @plan_impact_model "artifact_only_provider_counteroffer_plan_impact_summary"
  @review_model "artifact_only_provider_counteroffer_review_summary"
  @lock_deadline_status "provider_counteroffer_lock_deadline_status"

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:derived, "provider_counteroffer_report.v2"},
        trust: {:report, [{:fun, &Report.trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"reviewable_count", :sum_count, &Report.reviewable_count/1},
           {"counteroffer_status_counts", :count_maps,
            &Report.counts_by_field(
              &1,
              "counteroffer_status_counts",
              "provider_counteroffer_status"
            )},
           {"required_operator_action_counts", :count_maps,
            &Report.counts_by_field(
              &1,
              "required_operator_action_counts",
              "required_operator_action"
            )},
           lock_deadline_status_counts(),
           lock_deadline_status_ids(),
           {"review_counteroffer_ids", {:or_empty, :strings}, ids("review_counteroffer_ids")},
           {"counteroffer_cost_delta_count", :sum_count, &Report.cost_delta_count/1},
           {"counteroffer_timing_shift_count", :sum_count, &Report.timing_shift_count/1},
           {"counteroffer_start_delta_count", :sum_count,
            &Report.timing_delta_count(&1, "provider_counteroffer_start_delta_s")},
           {"counteroffer_end_delta_count", :sum_count,
            &Report.timing_delta_count(&1, "provider_counteroffer_end_delta_s")},
           {"counteroffer_duration_delta_count", :sum_count,
            &Report.timing_delta_count(&1, "provider_counteroffer_duration_delta_s")},
           {"counteroffer_lock_deadline_count", :sum_count, &Report.lock_deadline_count/1},
           {"earliest_counteroffer_lock_deadline_s", :min_number,
            &(&1
              |> Report.lock_deadline_values()
              |> Enum.reject(fn v -> is_nil(v) end)
              |> Enum.min(fn -> nil end))}
         ]},
        {:put, "counteroffer_cost_delta_total",
         fn reports -> reports |> Enum.map(&Report.cost_delta_total/1) |> Enum.sum() end},
        {:subset, &(&1["source_summary_model"] == @import_readiness_model),
         [
           {:put, "import_readiness_summary_count", &length/1},
           {:fields,
            [
              {"import_readiness_status_counts", :count_maps,
               &counts_or_value(&1, "import_readiness_status_counts", "import_readiness_status")},
              {"import_classification_counts", :count_maps,
               &counts_or_value(&1, "import_classification_counts", "import_classification")},
              {"provider_counteroffer_import_status_counts", :count_maps,
               &Map.get(&1, "provider_counteroffer_import_status_counts", %{})},
              lock_deadline_status_counts(),
              {"counteroffer_ids_by_import_status", :string_lists,
               &Map.get(&1, "counteroffer_ids_by_import_status", %{})},
              {"counteroffer_ids_by_required_import_action", :string_lists,
               &Map.get(&1, "counteroffer_ids_by_required_import_action", %{})},
              lock_deadline_status_ids(),
              {"review_counteroffer_ids", :strings, ids("review_counteroffer_ids")},
              {"no_import_required_counteroffer_ids", :strings,
               ids("no_import_required_counteroffer_ids")}
            ]}
         ], drop: :empty},
        {:subset, &(&1["source_summary_model"] == @plan_impact_model),
         [
           {:put, "plan_impact_summary_count", &length/1},
           {:fields,
            [
              {"plan_impact_status_counts", :count_maps, &value_counts(&1, "plan_impact_status")},
              {"affected_station_calendar_entry_ids", :strings,
               ids("affected_station_calendar_entry_ids")},
              {"affected_provider_entry_ids", :strings, ids("affected_provider_entry_ids")},
              {"impact_counteroffer_ids", :strings, ids("impact_counteroffer_ids")},
              {"timing_shift_counteroffer_ids", :strings, ids("timing_shift_counteroffer_ids")},
              {"cost_delta_counteroffer_ids", :strings, ids("cost_delta_counteroffer_ids")}
            ]}
         ], drop: :empty},
        {:subset, &(&1["source_summary_model"] == @review_model),
         [
           {:put, "review_summary_count", &length/1},
           {:fields,
            [
              {"counteroffer_review_status_counts", :count_maps,
               &value_counts(&1, "counteroffer_review_status")},
              {"counteroffer_negotiation_state_counts", :count_maps,
               &Map.get(&1, "counteroffer_negotiation_state_counts", %{})},
              lock_deadline_status_counts(),
              lock_deadline_status_ids(),
              {"review_counteroffer_ids", :strings, ids("review_counteroffer_ids")}
            ]}
         ], drop: :empty}
      ]
    }
  end

  # The report's own lock deadline status counts, or else those of its rows.
  defp lock_deadline_status_counts do
    {"counteroffer_lock_deadline_status_counts", :count_maps,
     fn report ->
       Map.get(report, "counteroffer_lock_deadline_status_counts") ||
         Report.counts_by_field(
           report,
           "counteroffer_lock_deadline_status_counts",
           @lock_deadline_status
         )
     end}
  end

  defp lock_deadline_status_ids do
    {"counteroffer_ids_by_lock_deadline_status", :string_lists,
     fn report ->
       Map.get(report, "counteroffer_ids_by_lock_deadline_status") ||
         Report.ids_by_field(report, @lock_deadline_status)
     end}
  end

  defp ids(field), do: &Map.get(&1, field, [])

  # The summary's count map, or else a count of its single value.
  defp counts_or_value(summary, counts_field, value_field),
    do: Map.get(summary, counts_field) || count_values([Map.get(summary, value_field)])

  defp value_counts(summary, field), do: count_values([Map.get(summary, field)])
end
