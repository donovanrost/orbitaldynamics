defmodule Orbital.Campaign.Planner.StrategicScoreTerms do
  @moduledoc false
  alias Orbital.CampaignEvidence.{ActivityTiming, DownlinkActivityNormalization, ScalarValues}
  alias Orbital.CampaignEvidence.Families.RiskKinds
  alias Orbital.Campaign.Planner.StrategyMetrics
  alias __MODULE__.{Exact, Native}

  @kinds ~w(
    contact_allocation
    provider_reservation_request
    station_reservation_conflict
    candidate_diff
    timeline_diff
    link_capacity
    contact_intent
    contact_contention
    operational_readiness
    contact_filter
    command_window
    objective_gap
    timeline_feedback
    operational_timeline
    maneuver_review
    operator_training
    import_readiness
    quality_gate
    approval_boundary
    timeline_integrity
    timeline_dependency_impact
    timeline_publication
    timeline_transition_application
    timeline_activity_state
    timeline_lifecycle
    timeline_precondition
    timeline_preservation
    timeline
    storage_downlink
    resource_projection
    resource_filter
    resource_availability
    resource_margin
    battery_depletion
    station_calendar
    station_reservation_expiration
    candidate_rejection
    provider_counteroffer
    model_acceptance
    validation_safety_case
    schema_validation
    refresh_budget
    refresh_freshness
    validation_refresh
    relay_data_path
    execution_feedback
  )a
  def kinds, do: @kinds
  def classifier, do: RiskKinds.classifier(@kinds)

  @names ~w(mission_value_score coverage_score revisit_score latency_penalty
     downlink_completion_score fuel_preservation_score schedule_stability_penalty
     asset_balance_score priority_commitment_score resource_score feedback_adjustment_score) ++
           Enum.map(@kinds, &"#{&1}_pressure_penalty") ++
           ~w(risk_penalty approval_load_penalty raw_score branch_probability expected_score)
  def names, do: @names

  # The caller selects evidence before scoring. In particular, approvals
  # are the original requirements, not the list returned by policy review.
  def prepare(branch, request, classifier, %{
        activities: rows,
        repair_terms: terms,
        indicators: indicators,
        approvals: approvals,
        resource_adjustment: resource,
        feedback_adjustment: adjustment,
        objectives: objectives,
        priority: priority
      }) do
    mode = Enum.any?(branch["events"], &(&1["type"] == "fuel_preservation_mode"))

    margin =
      case get_in(request.mission_state, ["resources", "fuel_margin"]) do
        nil -> 1.0
        n -> n
      end

    churn = Map.get(terms, "schedule_churn_penalty", 0.0)
    movement = Map.get(terms, "schedule_move_penalty", 0.0)
    resource = number(resource)
    adjustment = number(adjustment)
    changes = {mode, margin, churn, movement, resource, adjustment}
    risks = {length(indicators), classifier.(indicators), approvals}
    w = request.strategy_policy

    a =
      {w.mission_value_weight, w.coverage_weight, w.revisit_weight, w.latency_weight,
       w.downlink_completion_weight, w.fuel_preservation_weight}

    b =
      {w.schedule_stability_weight, w.asset_balance_weight, w.priority_commitment_weight,
       w.risk_weight, w.approval_load_weight, w.probability_weight}

    p = Map.get(branch, "probability", 1.0)
    ratio = if priority["required_target_ids"] != [], do: priority["ratio"]
    activities = Enum.map(rows, &activity/1)
    row = {activities, objectives, ratio, changes, risks, {a, b}, p}

    scalars = [
      margin,
      churn,
      movement,
      resource,
      adjustment,
      p | Tuple.to_list(a) ++ Tuple.to_list(b)
    ]

    # Rows outside these bounds can raise. Evaluate them before the next repair.
    with true <- Enum.all?(scalars, &StrategyMetrics.bounded?/1),
         true <- Enum.all?(objectives, &StrategyMetrics.ordinary?/1),
         bytes when is_integer(bytes) <- activity_bytes(activities, 0) do
      {:native, row, length(activities) + length(objectives), bytes}
    else
      _ -> {:ready, Exact.score(row)}
    end
  end

  defp number(value), do: ScalarValues.numeric_or_nil(value) || 0.0

  defp activity(a) do
    score = number(a["score"])
    id = a["scenario_id"]

    cond do
      a["type"] == "observe" ->
        {score, id, a["target_id"], ActivityTiming.activity_end(a), nil}

      DownlinkActivityNormalization.downlink?(a) ->
        {score, id, nil, nil, ActivityTiming.activity_start(a)}

      true ->
        {score, id, nil, nil, nil}
    end
  end

  defp activity_bytes([], bytes), do: bytes

  defp activity_bytes([{score, id, target, stop, start} | rest], bytes)
       when (is_nil(id) or is_binary(id)) and (is_nil(target) or is_binary(target)) do
    if StrategyMetrics.bounded?(score) and StrategyMetrics.bounded?(stop || start || 0) do
      activity_bytes(rest, bytes + byte_size(id || "") + byte_size(target || ""))
    end
  end

  defp activity_bytes(_, _), do: nil

  def score_batch(inputs) do
    rows = for {:native, row, _, _} <- inputs, do: row

    results =
      cond do
        rows == [] -> []
        length(rows) <= 8 and small?(inputs) -> Native.small(rows)
        true -> Native.large(rows)
      end

    {scores, []} =
      Enum.map_reduce(inputs, results, fn
        {:ready, score}, rest -> {decode(score), rest}
        {:native, row, _, _}, [:overflow | rest] -> {decode(Exact.score(row)), rest}
        {:native, _, _, _}, [score | rest] -> {decode(score), rest}
      end)

    scores
  end

  defp small?(inputs) do
    {cells, bytes} =
      Enum.reduce(inputs, {0, 0}, fn
        {:ready, _}, acc -> acc
        {:native, _, n, b}, {count, size} -> {count + n, size + b}
      end)

    cells <= 128 and bytes <= 16_384
  end

  defp decode({values, targets, revisits, completion}) when length(values) == length(@names) do
    {Map.new(Enum.zip(@names, values)),
     %{
       "coverage" => %{"observed_target_count" => targets},
       "revisit" => %{"revisit_count" => revisits},
       "downlink_completion" => StrategyMetrics.report(completion)
     }}
  end
end
