defmodule Orbital.MissionAnalysis.Attitude.Evaluator.Checks do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.{Model, Runner}
  alias Orbital.MissionAnalysis.Support.ReplayCache

  # Once an asset has bookings, replaying the whole timeline on a path
  # failure costs more than the sampled path work avoided on refusals.
  def order([], id, %{
        route_screens: true,
        resource: %{policy: %{compact_replay: true}, prepared: prepared}
      }) do
    if not ReplayCache.active?() and Enum.any?(Map.get(prepared, id, []), &Model.before_paths?/1),
      do: :before_paths,
      else: :after_paths
  end

  def order(_, _, _), do: :after_paths

  # Route audits assess the assembled timeline separately.
  def run(:paths_only, cache, _details, paths, _assess), do: paths.(cache)

  def run(:after_paths, cache, _details, paths, assess) do
    with {:ok, points, details, checked} <- paths.(cache) do
      finish(assess.(checked), points, details)
    end
  end

  def run(:before_paths, cache, details, paths, assess) do
    Budget.count_stage("early_resource_assessments")

    case assess.(cache) do
      {:error, _, _} = error ->
        error

      {:ok, %{"status" => status} = evidence, trial} when status != "violated" ->
        # Only work charges cross into path verification. A failing path
        # returns its own cache, without speculative ledgers or checkpoints.
        charged = put_in(cache.resource.evaluations, trial.resource.evaluations)
        charged = %{charged | evaluations: trial.evaluations}

        with {:ok, points, checked, next} <- paths.(charged) do
          committed =
            Map.merge(trial, Map.take(next, [:path, :relay_retry, :values, :evaluations]))

          finish({:ok, evidence, committed}, points, checked)
        end

      refusal ->
        Budget.count_stage("early_resource_refusals")
        finish(refusal, nil, details)
    end
  end

  defp finish({:screened, witness, cache}, _, details),
    do:
      {:infeasible, :resource_feasibility_violated, Map.put(details, "route_screen", witness),
       cache}

  defp finish({:ok, evidence, cache}, points, details) do
    details = Map.put(details, "resource_checks", Runner.brief(evidence))

    case evidence["status"] do
      "supported" -> {:ok, points, details, cache}
      "not_enabled" -> {:ok, points, details, cache}
      "violated" -> {:infeasible, :resource_feasibility_violated, details, cache}
      "unknown" -> {:unknown, :resource_feasibility_unknown, details, cache}
    end
  end

  defp finish({:error, _, _} = error, _, _), do: error
end
