defmodule Orbital.MissionAnalysis.Resource.Replay do
  @moduledoc false
  alias Orbital.MissionAnalysis.Attitude.{Detours, Horizon}
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.Battery
  alias Orbital.MissionAnalysis.Support.{Lookahead, ReplayCache}

  def stream(
        rows,
        policy,
        state_at,
        %{resource_lookahead: {workers, project}} = cache,
        idle,
        assess
      ) do
    jobs = Enum.map(rows, &{kind(&1, policy, cache.resource), &1})
    booked = Enum.count(jobs, &match?({:booked, _}, &1))

    bound =
      length(policy.resources.sample_steps_s) * (policy.resources.max_intervals_per_asset + 1)

    gate = gate(jobs, booked, bound, policy, cache)
    Budget.count_stage("booked_gate_#{gate}")
    Budget.count_stage("booked_eligible", booked)

    values = if gate == :enabled, do: partition(cache.values), else: %{}

    jobs =
      for {kind, row} <- jobs do
        if kind == :booked and gate != :enabled, do: {:inline, row}, else: {kind, row}
      end

    Lookahead.stream(jobs, workers, fn kind, {id, asset, timeline} ->
      local = slice(policy, id)
      # A bound direction callback can close over the full fleet sampler.
      # Project only the angular sessions, then bind the worker's own shard.
      {local, rules} =
        if local.assets[id][:keep_out] do
          names = for cone <- local.assets[id].keep_out.cones, do: {id, cone.id}
          path = %{policy: local.path_constraints, sessions: Map.take(cache.path.sessions, names)}
          {update_in(local.assets[id], &Map.delete(&1, :keep_out)), path}
        else
          {local, nil}
        end

      shard = project.(id)
      prepared = Map.take(cache.resource.prepared, [id])

      case kind do
        :idle ->
          fn ->
            shard.(fn sample, refinement ->
              local =
                if rules,
                  do: Detours.bind_asset(local, asset, rules, refinement, sample),
                  else: local

              local_cache = %{
                resource: %{prepared: prepared},
                idle_battery_source: {sample, refinement}
              }

              idle.(asset, local, sample, local_cache)
            end)
          end

        :booked ->
          input = input(id, timeline, local, prepared, values, cache, state_at)

          job = fn ->
            shard.(fn sample, refinement ->
              local =
                if rules,
                  do: Detours.bind_asset(local, asset, rules, refinement, sample),
                  else: local

              {memo, boundaries} = input
              searches = Map.new(boundaries, fn {key, value} -> {key, [{sample, value}]} end)

              memo =
                Map.merge(memo, %{
                  resource_boundary_searches: searches,
                  contact_source: {sample, refinement}
                })

              {status, result, next} = assess.(asset, timeline, local, sample, memo)
              {:booked, {status, result}, next.evaluations, next.resource.evaluations}
            end)
          end

          if Budget.timing?(),
            do: Budget.peak_stage("booked_projection_bytes", :erlang.external_size(job))

          job
      end
    end)
    |> Stream.map(fn
      {row, :zero} ->
        {row, nil}

      {row, {:booked, _, a, r} = result} ->
        check!(a, r, bound)
        Budget.count_stage("booked_completed")
        {row, result}

      {{_, _, [_ | _]} = row, nil} when gate == :enabled ->
        Budget.count_stage("booked_lost_reservation_per_kind", bound)
        {row, nil}

      other ->
        other
    end)
  end

  def stream(rows, _, _, _, _, _) do
    Budget.count_stage("booked_gate_serial")
    Stream.map(rows, &{&1, nil})
  end

  def check!(a, r, bound) when a <= bound and r <= bound, do: :ok
  def check!(_, _, _), do: raise("resource replay exceeded its callback reservation")

  # A complete compact grid has at most limit intervals plus its initial
  # evaluation. Each battery input needs at most one uncached orientation.
  # Cover even inconclusive idle proofs and one lost attempt per booked row.
  defp gate(jobs, booked, bound, policy, cache) do
    required = (Enum.count(jobs, &match?({:idle, _}, &1)) + 2 * booked) * bound
    # Global feedback still verifies both endpoints after this sweep. Those
    # callbacks must fit even if every booked worker lost its entire grant.
    endpoints = Enum.sum_by(jobs, fn {_, {_, _, timeline}} -> 2 * length(timeline) end)

    cond do
      Enum.any?(jobs, &match?({:inline, _}, &1)) -> :ineligible
      booked == 0 -> :no_booked
      ReplayCache.active?() -> :replay_cache
      policy.max_evaluations - cache.evaluations < required -> :attitude
      policy.resources.max_evaluations - cache.resource.evaluations < required -> :resource
      true -> Budget.replay_gate(2 * required + endpoints)
    end
  end

  defp kind({id, asset, timeline}, policy, resource) do
    cond do
      not Map.has_key?(resource.prepared, id) or not is_nil(Horizon.readiness(asset, policy)) ->
        :zero

      true ->
        with [%{module: Battery, session: session}] <- resource.prepared[id],
             true <- Battery.replay_deterministic?(session) do
          cond do
            timeline == [] -> :idle
            Enum.all?(timeline, &safe_pointing?(&1, id, resource)) -> :booked
            true -> :inline
          end
        else
          _ -> :inline
        end
    end
  end

  defp safe_pointing?(%{"request_id" => request}, id, resource) do
    with %{model: model} <- resource.requests[request],
         {:ok, session} <- Map.fetch(resource.sessions, {id, request}),
         true <- function_exported?(model, :replay_safe_pointing?, 1) do
      model.replay_safe_pointing?(session) == true
    else
      _ -> false
    end
  end

  defp safe_pointing?(_, _, _), do: false

  defp partition(values) do
    Budget.time_stage("resource_partition", fn ->
      slices =
        Enum.reduce(values, %{}, fn {{_, id, _, _} = key, value}, acc ->
          Map.put(acc, id, Map.put(Map.get(acc, id, %{}), key, value))
        end)

      if Budget.timing?(),
        do: Budget.peak_stage("resource_partition_bytes", :erlang.external_size(slices))

      slices
    end)
  end

  defp input(id, timeline, policy, prepared, values, cache, state_at) do
    ids = Enum.uniq(Enum.map(timeline, & &1["request_id"]))

    runtime = %{
      policy: policy.resources,
      evaluations: 0,
      prepared: prepared,
      requests: Map.take(cache.resource.requests, ids),
      sessions: Map.take(cache.resource.sessions, Enum.map(ids, &{id, &1}))
    }

    [model] = prepared[id]
    key = {id, model.id, policy.horizon.start, policy.horizon.stop}

    boundaries =
      for {sampler, result} <- Map.get(cache[:resource_boundary_searches] || %{}, key, []),
          sampler === state_at,
          do: {key, result}

    {%{resource: runtime, evaluations: 0, values: Map.get(values, id, %{})}, boundaries}
  end

  defp slice(policy, id) do
    %{
      policy
      | assets: Map.take(policy.assets, [id]),
        resources: %{policy.resources | assets: Map.take(policy.resources.assets, [id])},
        path_constraints: %{
          policy.path_constraints
          | assets: Map.take(policy.path_constraints.assets, [id])
        },
        horizon: %{policy.horizon | terminals: Map.take(policy.horizon.terminals, [id])}
    }
  end
end
