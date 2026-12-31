defmodule Orbital.Replanning.RepairReplacementSelection do
  @moduledoc false

  alias Orbital.Campaign.Planner.StrategyMetrics
  alias Orbital.Replanning.RepairNative

  alias Orbital.Contacts.ContactPlanning.LinkCapacity
  alias Orbital.Resources.ResourceProjection

  alias Orbital.{
    CampaignEvidence.ActivityIdentity,
    CampaignEvidence.ActivityTiming,
    CampaignEvidence.RepairActivityIdentity,
    Campaign.Planner.RepairCandidateDiff,
    Replanning.RepairPolicySemantics,
    Replanning.RepairReplacementIntent,
    CampaignEvidence.ResourceProjectionRisk,
    CampaignEvidence.ScalarValues
  }

  def candidate(activity, type, acc, context) do
    select(activity, type, acc, context)
  end

  def downlink_candidate(activity, acc, context) do
    select(activity, "downlink", acc, context)
  end

  defp select(activity, intent_type, acc, context) do
    context.candidates
    |> Enum.reject(&(ActivityIdentity.activity_id(&1) == ActivityIdentity.activity_id(activity)))
    |> Enum.reject(
      &MapSet.member?(context.selected_activity_ids, ActivityIdentity.activity_id(&1))
    )
    |> Enum.reject(&MapSet.member?(acc.used_replacement_ids, ActivityIdentity.activity_id(&1)))
    |> Enum.filter(&RepairReplacementIntent.candidate_kind_matches?(&1, intent_type))
    |> Enum.filter(&ActivityTiming.within_remaining_horizon?(&1, context.remaining_horizon))
    |> Enum.filter(&(ActivityTiming.activity_start(&1) >= context.current_epoch_s))
    |> Enum.reject(
      &RepairPolicySemantics.degraded_incompatible?(
        &1,
        context.degraded_modes,
        context.repair_policy
      )
    )
    |> Enum.reject(
      &MapSet.member?(
        Map.get(context, :rejected_replacement_candidate_ids, MapSet.new()),
        ActivityIdentity.activity_id(&1)
      )
    )
    |> Enum.reject(fn candidate ->
      Enum.any?(acc.activities, &ActivityTiming.overlaps?(candidate, &1))
    end)
    |> Enum.filter(&RepairReplacementIntent.matches?(activity, &1, intent_type))
    |> reject_duplicate_candidate_ids()
    |> rank(activity, acc, context)
  end

  defp rank([], _, _, _), do: nil

  defp rank(candidates, source, acc, context) do
    diffs =
      context
      |> Map.get(:candidate_diff_replacements, %{})
      |> RepairCandidateDiff.replacement_map_rows()

    source_start = ActivityTiming.activity_start(source)
    weights = if is_map(context.scoring_policy), do: weights(context.scoring_policy)

    # A wide subtraction or product can fail before the next report is read.
    # Only defer arithmetic until after all projections when it cannot raise.
    rows =
      if weights && ordinary?(candidates, source_start, weights) do
        candidates
        |> Enum.map(fn candidate ->
          diff = candidate_diff(diffs, source, candidate)
          prepare(candidate, diff, source, acc, context)
        end)
        |> rank_batch(source_start, weights)
      else
        candidates
        |> Enum.map(fn candidate ->
          diff = candidate_diff(diffs, source, candidate)
          churn = abs(ActivityTiming.activity_start(candidate) - source_start)
          costs = weights || weights(context.scoring_policy)
          evidence = prepare(candidate, diff, source, acc, context)
          {evidence, evaluate(evidence, churn, costs)}
        end)
        |> sort_rows()
      end

    selected_candidate(rows)
  end

  defp ordinary?(candidates, source_start, {cost, move, risk}) do
    Enum.all?([source_start, cost, move, risk], &StrategyMetrics.bounded?/1) and
      Enum.all?(candidates, fn candidate ->
        is_binary(ActivityIdentity.activity_id(candidate)) and
          StrategyMetrics.bounded?(ActivityTiming.activity_start(candidate)) and
          StrategyMetrics.bounded?(candidate_score(candidate))
      end)
  end

  defp rank_batch(rows, start, weights) do
    batch = {start, weights, Enum.map(rows, &offer/1)}

    result =
      cond do
        not Enum.all?(rows, &bounded_link?(&1.link)) ->
          :overflow

        length(rows) <= 128 and Enum.sum_by(rows, &byte_size(&1.id)) <= 16_384 ->
          RepairNative.rank_small(batch)

        true ->
          RepairNative.rank_large(batch)
      end

    case result do
      :overflow ->
        rows
        |> Enum.map(&{&1, evaluate(&1, abs(&1.start - start), weights)})
        |> sort_rows()

      ranked ->
        indexed = List.to_tuple(rows)

        Enum.map(ranked, fn {index, terms, shortfall} ->
          evidence = elem(indexed, index)
          {%{evidence | shortfall: shortfall}, terms}
        end)
    end
  end

  defp bounded_link?(nil), do: true

  defp bounded_link?({required, selected}),
    do: StrategyMetrics.bounded?(required) and StrategyMetrics.bounded?(selected)

  defp offer(e) do
    {e.id, not is_nil(e.diff), e.score, e.start,
     {e.station != [], e.intent != [], e.contention != []}, e.link, e.risk_count}
  end

  defp weights(policy) do
    {numeric_policy_value(policy, "schedule_churn_cost_weight", 100.0),
     numeric_policy_value(policy, "schedule_move_cost_weight", 0.01),
     numeric_policy_value(policy, "risk_weight", 1.0)}
  end

  defp candidate_diff(diffs, source, candidate) do
    diffs
    |> Enum.filter(&candidate_diff_row_matches?(&1, source, candidate))
    |> RepairCandidateDiff.match("source")
  end

  defp prepare(candidate, diff, source, acc, context) do
    id = ActivityIdentity.activity_id(candidate)
    station = pressure(context, :station_pressure_sources_by_candidate_id, id)
    intent = pressure(context, :contact_intent_pressure_by_candidate_id, id)
    contention = pressure(context, :contact_contention_resolution_group_ids_by_candidate_id, id)
    projected = projected_activities(source, candidate, acc, context)

    link =
      LinkCapacity.report(projected, projected,
        policy: context.link_capacity_policy,
        source: "campaign_repair.replacement_projection"
      )

    risks = resource_risks(projected, context.source_resource_summaries, id)

    %{
      candidate: candidate,
      id: id,
      diff: diff,
      score: candidate_score(candidate),
      start: ActivityTiming.activity_start(candidate),
      station: station,
      intent: intent,
      contention: contention,
      risks: risks,
      risk_count: if(context.source_resource_summaries != [], do: length(risks)),
      link:
        link_volumes(
          link["required_downlink_mb"],
          link["selected_capacity_adjusted_throughput_mb"]
        ),
      shortfall: link["selected_downlink_shortfall_mb"]
    }
  end

  defp link_volumes(required, selected) when is_number(required) and is_number(selected),
    do: {required, selected}

  defp link_volumes(_, _), do: nil

  defp pressure(context, key, id), do: context |> Map.get(key, %{}) |> Map.get(id, [])

  defp evaluate(e, churn, {cost, move, risk}) do
    station = if e.station == [], do: 0.0, else: risk
    intent = if e.intent == [], do: 0.0, else: risk
    contention = if e.contention == [], do: 0.0, else: risk
    link = if ScalarValues.positive_number?(e.shortfall), do: risk, else: 0.0
    resource = if e.risk_count, do: e.risk_count * risk, else: 0.0
    score = e.score - cost - churn * move - station - intent - contention - link - resource

    {churn, -cost, -(churn * move),
     {negative_penalty(station), negative_penalty(intent), negative_penalty(contention),
      negative_penalty(link), negative_penalty(resource)}, score}
  end

  defp sort_rows(rows) do
    Enum.sort_by(rows, fn {e, terms} ->
      {is_nil(e.diff), -elem(terms, 4), elem(terms, 0), e.start, e.id}
    end)
  end

  defp row(e, {churn, cost, move, {station, intent, contention, link, resource}, score}) do
    %{
      "candidate_id" => e.id,
      "semantic_candidate_diff_match" => not is_nil(e.diff),
      "candidate_diff_priority" => if(e.diff, do: 0, else: 1),
      "candidate_score" => e.score,
      "schedule_churn_s" => churn,
      "schedule_churn_penalty" => cost,
      "schedule_move_penalty" => move,
      "station_calendar_pressure_penalty" => station,
      "contact_intent_pressure_penalty" => intent,
      "contact_contention_resolution_pressure_penalty" => contention,
      "link_capacity_pressure_penalty" => link,
      "resource_projection_pressure_penalty" => resource,
      "ranking_score" => score
    }
    |> maybe_put_nonempty("station_calendar_pressure_sources", e.station)
    |> maybe_put_nonempty("contact_intent_pressure_statuses", e.intent)
    |> maybe_put_nonempty("contact_contention_resolution_group_ids", e.contention)
    |> maybe_put_nonempty("resource_projection_pressure_risk_indicators", e.risks)
    |> put_link(e.link, e.shortfall)
  end

  defp put_link(row, {required, selected}, shortfall)
       when is_number(shortfall) and shortfall > 0 do
    row
    |> Map.put("link_capacity_pressure_required_downlink_mb", required)
    |> Map.put(
      "link_capacity_pressure_selected_capacity_adjusted_throughput_mb",
      selected
    )
    |> Map.put("link_capacity_pressure_shortfall_mb", shortfall)
  end

  defp put_link(row, _, _), do: row

  defp selected_candidate([{selected, terms} | _] = ranked_candidates) do
    selected_candidate_id = selected.id

    rows =
      Enum.with_index(ranked_candidates, 1)
      |> Enum.map(fn {{e, values}, rank} ->
        row(e, values)
        |> Map.put("rank", rank)
        |> Map.put("selected", e.id == selected_candidate_id)
      end)

    %{
      candidate: selected.candidate,
      candidate_diff: selected.diff,
      churn_s: elem(terms, 0),
      ranking: %{
        "model" => "greedy_repair_replacement_ranking",
        "selection_scope" => "viable_unique_candidates_within_repair_intent",
        "selected_candidate_id" => selected_candidate_id,
        "evaluated_candidate_count" => length(rows),
        "rows" => rows,
        "global_optimization" => false
      }
    }
  end

  defp reject_duplicate_candidate_ids(candidates) do
    candidates
    |> Enum.group_by(&ActivityIdentity.activity_id/1)
    |> Enum.flat_map(fn
      {_candidate_id, [candidate]} -> [candidate]
      {_candidate_id, _duplicates} -> []
    end)
  end

  defp candidate_diff_row_matches?(row, source, candidate) do
    source_window_id = RepairActivityIdentity.source_window_id(source)

    row["replacement_candidate_id"] == ActivityIdentity.activity_id(candidate) and
      (row["id"] == ActivityIdentity.activity_id(source) or
         (not is_nil(source_window_id) and row["source_window_id"] == source_window_id))
  end

  defp candidate_score(candidate),
    do: ScalarValues.numeric_or_nil(Map.get(candidate, "score")) || 0.0

  defp projected_activities(source, candidate, acc, context) do
    future_planned_activities =
      Enum.filter(
        context.planned_activities,
        &(activity_sort_key(&1) > activity_sort_key(source))
      )

    acc.activities ++ [candidate | future_planned_activities]
  end

  defp resource_risks(_, [], _), do: []

  defp resource_risks(projected, summaries, id) do
    projected
    |> ResourceProjection.report(summaries,
      model: "thin_repair_replacement_resource_projection",
      source: "source_resource_summaries"
    )
    |> ResourceProjectionRisk.risk_indicators()
    |> Enum.map(&Map.put(&1, "candidate_id", id))
  end

  defp activity_sort_key(activity) do
    {ActivityTiming.activity_start(activity), ActivityIdentity.activity_id(activity)}
  end

  defp numeric_policy_value(policy, key, default) do
    case ScalarValues.numeric_or_nil(Map.get(policy, key)) do
      value when is_number(value) -> value
      _value -> default
    end
  end

  defp negative_penalty(value) when value == 0, do: 0.0
  defp negative_penalty(value), do: -value

  defp maybe_put_nonempty(map, _key, []), do: map
  defp maybe_put_nonempty(map, key, values), do: Map.put(map, key, values)
end
