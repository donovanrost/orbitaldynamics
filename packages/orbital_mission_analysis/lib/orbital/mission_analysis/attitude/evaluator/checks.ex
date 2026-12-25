defmodule Orbital.MissionAnalysis.Attitude.Evaluator.Checks do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.Runner
  alias Orbital.MissionAnalysis.Support.ReplayCache

  def order(timeline, start, id, %{
        route_screens: true,
        resource: %{policy: %{compact_replay: true}, prepared: prepared}
      }) do
    models = Map.get(prepared, id, [])

    if Enum.any?(models, &early?(&1.screen_order, timeline)) and not ReplayCache.active?() and
         (timeline == [] or List.last(timeline)["ends_at_s"] <= start),
       do: {:before_paths, timeline},
       else: :after_paths
  end

  def order(_, _, _, _), do: :after_paths

  defp early?(:append, _), do: true
  defp early?(:first_booking, []), do: true
  defp early?(_, _), do: false

  def early(result, cache, details, paths) do
    Budget.count_stage("early_resource_assessments")

    case result do
      {:error, _, _} = error ->
        error

      {:ok, %{"status" => status} = evidence, trial} when status != "violated" ->
        # Only work charges cross into path verification. A failing path
        # returns its own cache, without speculative ledgers or checkpoints.
        charged = put_in(cache.resource.evaluations, trial.resource.evaluations)
        charged = %{charged | evaluations: trial.evaluations}

        with {:ok, points, checked, next} <- paths.(charged) do
          # Keep this list in sync with the persistent keys written by path checks.
          committed =
            Map.merge(trial, Map.take(next, [:path, :relay_retry, :values, :evaluations]))

          finish({:ok, evidence, committed}, points, checked)
        end

      refusal ->
        Budget.count_stage("early_resource_refusals")
        finish(refusal, nil, details)
    end
  end

  def finish({:screened, witness, cache}, _, details),
    do:
      {:infeasible, :resource_feasibility_violated, Map.put(details, "route_screen", witness),
       cache}

  def finish({:ok, evidence, cache}, points, details) do
    details = Map.put(details, "resource_checks", Runner.brief(evidence))

    case evidence["status"] do
      "supported" -> {:ok, points, details, cache}
      "not_enabled" -> {:ok, points, details, cache}
      "violated" -> {:infeasible, :resource_feasibility_violated, details, cache}
      "unknown" -> {:unknown, :resource_feasibility_unknown, details, cache}
    end
  end

  def finish({:error, _, _} = error, _, _), do: error
end
