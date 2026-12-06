defmodule Orbital.CampaignEvidence.Families.ObjectiveSatisfaction.Summary do
  @moduledoc """
  The summary declaration of the `objective_satisfaction_report.v1` reports of a candidate
  refresh (see `Orbital.Lineage.Summary`): their rows, the objective gaps they record and the
  stations, targets, collections and activities the rows name.
  """

  alias Orbital.CampaignEvidence.Families.SourceRows
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceObjectives.ObjectiveSatisfaction
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Counts
  alias Orbital.CampaignEvidence.CollectionLatencyObjectiveType
  alias Orbital.CampaignEvidence.TargetObservationObjectiveType

  # Objective satisfaction statuses counted under each status category.
  @status_groups [
    {"met", ~w(satisfied complete completed selected met)},
    {"unmet",
     ~w(unsatisfied not_satisfied not_met missing missed failed late overdue violated breached)},
    {"partial",
     ~w(partial shortfall insufficient below_target below_threshold under_target under_threshold gap has_gap at_risk needs_replan needs_refresh requires_attention degraded behind_plan)},
    {"candidate_available", ~w(candidate_found candidate_window_available viable_candidate)},
    {"no_candidate_window", ~w(no_candidate no_window no_viable_candidate)}
  ]

  @status_categories for {category, statuses} <- @status_groups,
                         status <- statuses,
                         into: %{},
                         do: {status, category}

  @downlink_gap_objectives ["downlink_completion", "required_downlink_completion"]
  @target_gap_objectives ["target_coverage", "coverage", "priority_commitment", "target_revisit"]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "objective_satisfaction_report.v1"},
        trust: {:report, [{:fun, &row_trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &length(Map.get(&1, "rows", []))},
           {"gap_row_count", :sum_count,
            &count_rows(&1, fn row -> ObjectiveSatisfaction.gap_status?(row["status"]) end)},
           {"downlink_gap_row_count", :sum_count,
            &count_rows(&1, fn row -> gap_objective?(row, @downlink_gap_objectives) end)},
           {"target_gap_row_count", :sum_count,
            &count_rows(&1, fn row -> gap_objective?(row, target_gap_objectives()) end)},
           {"collection_latency_gap_row_count", :sum_count,
            &count_rows(&1, fn row ->
              gap_objective?(row, CollectionLatencyObjectiveType.aliases())
            end)},
           {"status_counts", :count_maps,
            &(&1
              |> rows()
              |> Counts.normalized_rows("status", fn status -> status_category(status) end))},
           {"objective_type_counts", :count_maps,
            &(&1 |> rows() |> Counts.normalized_rows("objective"))}
         ] ++
           SourceRows.identity_fields(
             &rows/1,
             &ObjectiveSatisfaction.station_id/1,
             &ObjectiveSatisfaction.source_activity_ids/1
           )}
      ]
    }
  end

  defp rows(report),
    do: report |> Map.get("rows", []) |> Enum.map(&ObjectiveSatisfaction.normalize_row/1)

  defp count_rows(report, predicate), do: report |> rows() |> Enum.count(predicate)

  defp gap_objective?(row, objectives) do
    ObjectiveSatisfaction.gap_status?(row["status"]) and
      ObjectiveSatisfaction.objective_type(row) in objectives
  end

  defp target_gap_objectives,
    do: @target_gap_objectives ++ TargetObservationObjectiveType.aliases()

  defp status_category(status) when is_boolean(status), do: if(status, do: "met", else: "unmet")

  defp status_category(status) do
    status = NormalizedToken.value(status)
    Map.get(@status_categories, status) || status
  end

  defp row_trust_boundaries(%{"rows" => rows} = report) when is_list(rows),
    do: SourceRows.trust_boundaries(rows, report, &ObjectiveSatisfaction.trust_boundary/1)

  defp row_trust_boundaries(_report), do: []
end
