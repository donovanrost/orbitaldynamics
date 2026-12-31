defmodule Orbital.Replanning.RepairScoreTerms do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.Families.LinkCapacity.Branches, as: LinkCapacityBranches

  alias Orbital.CampaignEvidence.ActivityIdentity

  alias Orbital.ReplanningEvidence.ContactIntentRows.PressureBranches,
    as: ContactIntentPressureBranches

  alias Orbital.CampaignEvidence.DownlinkActivityNormalization
  alias Orbital.ReplanningEvidence.OperationalReadinessPressureEvents
  alias Orbital.ReplanningEvidence.QualityGatePressureEvents
  alias Orbital.ReplanningEvidence.RepairContactAllocationPressure
  alias Orbital.ReplanningEvidence.RepairContactContentionResolutionPressure
  alias Orbital.ReplanningEvidence.RepairReadinessPressure
  alias Orbital.ReplanningEvidence.RepairRefreshPressure
  alias Orbital.ReplanningEvidence.RepairSourceFilterPressure
  alias Orbital.CampaignEvidence.ResourceProjectionRisk
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.StationCalendarPressureBranches

  alias Orbital.Campaign.Planner.StrategyMetrics
  alias Orbital.Replanning.RepairNative, as: Native

  @pressure_keys ~w(
    resource_projection_pressure_penalty
    link_capacity_pressure_penalty
    station_calendar_pressure_penalty
    contact_filter_pressure_penalty
    contact_allocation_pressure_penalty
    contact_contention_resolution_pressure_penalty
    contact_intent_pressure_penalty
    resource_filter_pressure_penalty
    candidate_diff_pressure_penalty
    refresh_freshness_pressure_penalty
    refresh_budget_pressure_penalty
    candidate_rejection_pressure_penalty
    operational_readiness_pressure_penalty
    quality_gate_pressure_penalty
  )

  def pressure_keys, do: @pressure_keys

  def build(activities, deltas, evidence, policy) do
    scores = Enum.map(activities, &candidate_score/1)
    # A wide sum can fail before a missing delta field. Finish exceptional
    # arithmetic at each original boundary before reading later evidence.
    ordinary_scores = Enum.all?(scores, &StrategyMetrics.bounded?/1)
    unless ordinary_scores, do: Enum.sum(scores)

    actions = Enum.map(deltas, &action(&1.repair_action))
    seconds = Enum.map(activities, &(get_in(&1, ["repair", "schedule_churn_s"]) || 0.0))
    ordinary_seconds = Enum.all?(seconds, &StrategyMetrics.bounded?/1)
    unless ordinary_seconds, do: Enum.sum(seconds)

    churn = numeric_policy_value(policy, "schedule_churn_cost_weight", 100.0)
    move = numeric_policy_value(policy, "schedule_move_cost_weight", 0.01)
    input = {scores, actions, seconds, churn, move}

    ordinary =
      ordinary_scores and ordinary_seconds and StrategyMetrics.bounded?(churn) and
        StrategyMetrics.bounded?(move)

    schedule = unless ordinary, do: exact_schedule(input)
    counts = pressure_counts(evidence, activities)
    risk = numeric_policy_value(policy, "risk_weight", 1.0)

    if schedule do
      exact_terms(schedule, counts, risk)
    else
      evaluate(input, counts, risk)
    end
  end

  defp action("moved"), do: :moved
  defp action("replaced"), do: :replaced
  defp action("canceled"), do: :canceled
  defp action("suppressed"), do: :suppressed
  defp action(_), do: :unaffected

  defp evaluate({scores, actions, _, _, _} = input, counts, risk) do
    row = {input, counts, risk}

    result =
      cond do
        not StrategyMetrics.bounded?(risk) or not Enum.all?(counts, &StrategyMetrics.bounded?/1) ->
          :overflow

        length(scores) + length(actions) <= 256 ->
          Native.small(row)

        true ->
          Native.large(row)
      end

    case result do
      :overflow ->
        exact_terms(exact_schedule(input), counts, risk)

      {score, activity, churn, move, penalties} ->
        {score, assemble(activity, churn, move, penalties)}
    end
  end

  defp exact_schedule({scores, actions, seconds, churn, move}) do
    activity = Enum.sum(scores)
    changes = Enum.count(actions, &(&1 != :unaffected))
    moved = Enum.sum(seconds)
    {activity, -(changes * churn), -(moved * move)}
  end

  defp exact_terms({activity, churn, move}, counts, risk) do
    penalties =
      Enum.map(counts, fn count ->
        penalty = -count * risk
        if count > 0, do: penalty
      end)

    terms = assemble(activity, churn, move, penalties)
    {Enum.sum(Map.values(terms)), terms}
  end

  defp assemble(activity, churn, move, penalties) do
    base = %{
      "activity_score" => activity,
      "schedule_churn_penalty" => churn,
      "schedule_move_penalty" => move
    }

    Enum.zip_reduce(@pressure_keys, penalties, base, fn
      _, nil, terms -> terms
      key, value, terms -> Map.put(terms, key, value)
    end)
  end

  defp pressure_counts(evidence, activities) do
    [
      repair_resource_projection_pressure_count(evidence.resource_projection),
      repair_link_capacity_pressure_count(evidence.link_capacity),
      repair_station_calendar_pressure_count(
        evidence.station_calendar,
        evidence.contact_allocation,
        activities
      ),
      RepairSourceFilterPressure.suppressed_count(evidence.contact_filter),
      RepairContactAllocationPressure.unusable_count(evidence.contact_allocation),
      RepairContactContentionResolutionPressure.selected_count(
        evidence.contact_contention_resolution,
        activities
      ),
      repair_contact_intent_pressure_count(evidence.contact_intent, activities),
      RepairSourceFilterPressure.suppressed_count(evidence.resource_filter),
      RepairRefreshPressure.candidate_diff_count(evidence.candidate_diff),
      RepairRefreshPressure.freshness_count(evidence.refresh_freshness),
      RepairRefreshPressure.budget_count(evidence.refresh_budget),
      RepairSourceFilterPressure.candidate_rejection_count(
        evidence.candidate_rejection,
        &Encoding.stringify_keys/1
      ),
      RepairReadinessPressure.operational_count(
        evidence.operational_readiness,
        &OperationalReadinessPressureEvents.reviewable?/1
      ),
      RepairReadinessPressure.quality_gate_count(
        evidence.quality_gate,
        &QualityGatePressureEvents.reviewable?/1
      )
    ]
  end

  defp repair_contact_intent_pressure_count(contact_intents, activities)
       when is_list(contact_intents) and is_list(activities) do
    selected_activity_ids =
      activities
      |> Enum.filter(&DownlinkActivityNormalization.downlink?/1)
      |> Enum.map(&ActivityIdentity.activity_id/1)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> MapSet.new()

    contact_intents
    |> Enum.filter(&is_map/1)
    |> Enum.map(&{"campaign_repair.source_contact_intents", &1})
    |> ContactIntentPressureBranches.identity_set()
    |> Enum.map(&elem(&1, 1))
    |> MapSet.new()
    |> MapSet.intersection(selected_activity_ids)
    |> MapSet.size()
  end

  defp repair_contact_intent_pressure_count(_contact_intents, _activities), do: 0

  defp repair_link_capacity_pressure_count(%{} = report),
    do: if(LinkCapacityBranches.selected_shortfall_pressure?(report), do: 1, else: 0)

  defp repair_link_capacity_pressure_count(_report), do: 0

  defp repair_station_calendar_pressure_count(
         station_calendar_report,
         contact_allocation_report,
         activities
       )
       when is_list(activities) do
    selected_activity_ids =
      activities
      |> Enum.map(&Map.get(&1, "id"))
      |> Enum.reject(&(&1 in [nil, ""]))
      |> MapSet.new()

    calendar_pressure_rows =
      case station_calendar_report do
        %{"affected_contacts" => rows} when is_list(rows) ->
          Enum.filter(rows, fn row ->
            MapSet.member?(selected_activity_ids, Map.get(row, "contact_id")) and
              StationCalendarPressureBranches.pressure?(row)
          end)

        _report ->
          []
      end

    calendar_pressure_candidate_ids =
      calendar_pressure_rows
      |> Enum.map(&Map.get(&1, "contact_id"))
      |> Enum.reject(&(&1 in [nil, ""]))
      |> MapSet.new()

    allocation_pressure_count =
      contact_allocation_report
      |> RepairContactAllocationPressure.candidate_ids()
      |> MapSet.intersection(selected_activity_ids)
      |> MapSet.difference(calendar_pressure_candidate_ids)
      |> MapSet.size()

    length(calendar_pressure_rows) + allocation_pressure_count
  end

  defp repair_station_calendar_pressure_count(_report, _allocation_report, _activities), do: 0

  defp repair_resource_projection_pressure_count(resource_projection_report) do
    resource_projection_report
    |> ResourceProjectionRisk.risk_indicators()
    |> length()
  end

  defp candidate_score(candidate),
    do: ScalarValues.numeric_or_nil(Map.get(candidate, "score")) || 0.0

  defp numeric_policy_value(policy, key, default) do
    case ScalarValues.numeric_or_nil(Map.get(policy, key, default)) do
      value when is_number(value) -> value
      _value -> default
    end
  end
end
