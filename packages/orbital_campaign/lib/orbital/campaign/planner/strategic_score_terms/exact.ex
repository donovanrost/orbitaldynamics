defmodule Orbital.Campaign.Planner.StrategicScoreTerms.Exact do
  @moduledoc false
  alias Orbital.Campaign.Planner.StrategyMetrics

  # Preserve VM arithmetic for wide integers and irregular identities.
  def score(
        {activities, objectives, priority, {mode, margin, churn, movement, resource, feedback},
         {risks, counts, approvals},
         {{mission, coverage, revisit, latency, completion, fuel},
          {stability, balance, commitment, risk, approval, probability}}, p}
      ) do
    observations = for {_, id, target, t, _} <- activities, not is_nil(t), do: {id, target, t}
    downlinks = for {_, id, _, _, t} <- activities, not is_nil(t), do: {id, t}
    targets = Enum.frequencies_by(observations, &elem(&1, 1))
    covered = map_size(Map.delete(targets, nil))
    revisits = length(observations) - map_size(targets)
    value = Enum.sum_by(activities, &elem(&1, 0)) * mission
    covered_score = covered * coverage
    revisit_score = revisits * revisit

    delay =
      Enum.sum_by(observations, fn {scenario, _, stop} ->
        for({id, start} <- downlinks, id == scenario, start >= stop, do: start - stop)
        |> Enum.min(fn -> 0.0 end)
      end)

    latency_penalty = -delay * latency
    service = StrategyMetrics.completion(objectives)
    downlink = elem(service, 4) * completion
    preservation = if(mode, do: margin, else: margin * 0.25) * fuel
    schedule = (churn + movement) * stability
    scenarios = for {_, id, _, _, _} <- activities, not is_nil(id), do: id
    loads = scenarios |> Enum.frequencies() |> Map.values()
    evenness = if loads == [], do: 0.0, else: 1.0 / (1.0 + Enum.max(loads) - Enum.min(loads))

    first = [
      value,
      covered_score,
      revisit_score,
      latency_penalty,
      downlink,
      preservation,
      schedule,
      evenness * balance,
      (priority || 0.0) * commitment,
      resource,
      feedback
    ]

    penalties = Enum.map(counts, &(-&1 * risk))

    terms =
      first ++ penalties ++ [-max(risks - Enum.sum(counts), 0) * risk, -approvals * approval]

    raw = Enum.reduce(terms, &(&2 + &1))
    {terms ++ [raw, p, raw * p * probability], covered, revisits, service}
  end
end
