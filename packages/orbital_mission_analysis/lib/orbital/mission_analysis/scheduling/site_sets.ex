defmodule Orbital.MissionAnalysis.Scheduling.SiteSets do
  @moduledoc false
  alias Orbital.MissionAnalysis.{Budget, Scheduling.SiteService}

  @relay_live_binary_floor_mib 16
  @quota_live_binary_floor_mib 4

  # One pending start per opportunity, even for long windows. A cell owns a
  # tentative evaluator state until the whole group clears every sample.
  def run(
        rows,
        requests,
        assets,
        sessions,
        options,
        separation,
        state_at,
        initial,
        evaluate,
        rollback \\ &discard/2
      ) do
    origins =
      Enum.reduce(requests, %{}, fn {_, r}, m ->
        Map.update(m, r.subject.id, r.starts_at_s, &min(&1, r.starts_at_s))
      end)

    remaining = Map.new(options.sites, fn {id, s} -> {id, s["service"]["seconds"]} end)

    context = %{
      requests: requests,
      assets: assets,
      sessions: sessions,
      options: options,
      separation: separation,
      state_at: state_at,
      evaluate: {evaluate, rollback},
      history: %{},
      stats: %{
        "cells_visited" => 0,
        "first_sample_passes" => 0,
        "physical_trials" => 0,
        "refusals" => 0,
        "rolled_back_sets" => 0,
        "committed_by_size" => %{}
      }
    }

    coverage? = Enum.any?(options.sites, fn {_, s} -> s["service"]["kind"] == "coverage" end)

    floor = if coverage?, do: @relay_live_binary_floor_mib, else: @quota_live_binary_floor_mib

    with_trial_binaries(initial, floor, fn ->
      if coverage? do
        Orbital.MissionAnalysis.Scheduling.Relay.run(
          rows,
          Map.put(context, :record, &record/4),
          initial
        )
      else
        quota(rows, origins, remaining, initial, context)
      end
    end)
  end

  # Packed trajectories and path batches can keep several MiB of binaries
  # live across trials. A smaller binary threshold repeatedly forces full
  # sweeps of the growing planner heap. The floor reserves no memory.
  # Relay trials retain larger batches. The smaller quota floor limits peak RSS.
  # https://www.erlang.org/doc/apps/erts/garbagecollection.html#virtual-binary-heap
  defp with_trial_binaries({:ok, _, _, _, %{route_screens: true} = cache}, mib, run) do
    {:garbage_collection, settings} = Process.info(self(), :garbage_collection)
    previous = settings[:min_bin_vheap_size]
    # Bound position cells stay live across every trial. Leave the same
    # headroom for transient binaries without repeatedly sweeping those inputs.
    bytes = mib * 1024 * 1024 + Map.get(cache, :detour_provider_bytes, 0)
    floor = div(bytes, :erlang.system_info(:wordsize))

    if previous < floor do
      Process.flag(:min_bin_vheap_size, floor)

      try do
        run.()
      after
        Process.flag(:min_bin_vheap_size, previous)
      end
    else
      run.()
    end
  end

  defp with_trial_binaries(_, _, run), do: run.()

  defp quota(rows, origins, remaining, initial, %{requests: requests, options: options} = context) do
    queue =
      Enum.reduce(rows, :gb_trees.empty(), fn row, q ->
        r = requests[row["request_id"]]
        site = r.subject.id
        origin = origins[site]
        index = ceil((row["starts_at_s"] - origin) / r.duration_s)

        enqueue(
          q,
          {origin, index, r.duration_s, -options.sites[site]["priority"], site},
          row,
          remaining
        )
      end)

    # The evaluator keeps decisions in reverse chronological order. Existing
    # commitments precede the search and never contribute to its trial count.
    {:ok, activities, seeded, balances, cache} = initial

    with {:ok, acts, trials, b, c} <-
           walk(queue, remaining, %{}, {:ok, activities, [], balances, cache}, context) do
      {:ok, acts, trials ++ seeded, b, c}
    end
  end

  defp enqueue(q, {origin, index, d, p, site} = slot, row, remaining) do
    t = origin + index * d

    if p < 0 and remaining[site] > 0 and t + d <= row["ends_at_s"] do
      key = {t, p, site}

      case :gb_trees.lookup(key, q) do
        :none -> :gb_trees.insert(key, {slot, [row]}, q)
        {:value, {_, rows}} -> :gb_trees.update(key, {slot, [row | rows]}, q)
      end
    else
      q
    end
  end

  defp walk(queue, remaining, last, state, ctx) do
    if :gb_trees.is_empty(queue) do
      {:ok, activities, _, balances, cache} = state
      decisions = ctx.history |> Map.values() |> Enum.sort(:desc) |> Enum.map(&elem(&1, 1))
      {:ok, activities, decisions, balances, Map.put(cache, :site_search, ctx.stats)}
    else
      {{t, p, site}, {{origin, index, d, _, _}, rows}, q} = :gb_trees.take_smallest(queue)

      result =
        if remaining[site] > 0 do
          Budget.time_stage("site_cells", fn -> cell(t, d, site, rows, last, state, ctx) end)
        else
          {:ok, state, [], :capped}
        end

      case result do
        {:ok, {:ok, acts, attempts, balances, cache}, chosen, screen} ->
          ctx = record(ctx, attempts, chosen, screen)
          next = {:ok, acts, [], balances, cache}

          remaining =
            if chosen == [], do: remaining, else: Map.update!(remaining, site, &max(0, &1 - d))

          last =
            Enum.reduce(chosen, last, fn row, m -> Map.put(m, row["asset_id"], {site, t + d}) end)

          q =
            Enum.reduce(
              rows -- chosen,
              q,
              &enqueue(&2, {origin, index + 1, d, p, site}, &1, remaining)
            )

          walk(q, remaining, last, next, ctx)

        error ->
          error
      end
    end
  end

  # An opportunity may be retried at later grid points. Keep one final
  # decision per opportunity, but count every physical attempt and refusal.
  defp record(ctx, _, _, :capped), do: ctx

  defp record(ctx, attempts, chosen, passed) do
    trials = length(attempts)
    accepted = Enum.count(attempts, &(&1["reason"] == "selected"))
    rollback? = chosen == [] and accepted > 0
    stats = ctx.stats

    stats = %{
      stats
      | "cells_visited" => stats["cells_visited"] + 1,
        "first_sample_passes" => stats["first_sample_passes"] + if(passed, do: 1, else: 0),
        "physical_trials" => stats["physical_trials"] + trials,
        "refusals" => stats["refusals"] + trials - accepted,
        "rolled_back_sets" => stats["rolled_back_sets"] + if(rollback?, do: 1, else: 0)
    }

    stats =
      if chosen == [],
        do: stats,
        else:
          Map.update!(
            stats,
            "committed_by_size",
            &Map.update(&1, Integer.to_string(length(chosen)), 1, fn n -> n + 1 end)
          )

    {history, _} =
      Enum.reduce(attempts, {ctx.history, stats["physical_trials"]}, fn d, {m, n} ->
        d =
          if rollback? and d["reason"] == "selected",
            do: %{d | "reason" => "site_set_incomplete"},
            else: d

        {Map.update(m, d["opportunity_id"], {n, d}, &max(&1, {n, d})), n - 1}
      end)

    %{ctx | history: history, stats: stats}
  end

  defp cell(t, d, site, rows, last, {:ok, _, _, balances, _} = state, ctx) do
    ts = SiteService.times(t, t + d)
    request = ctx.requests[hd(rows)["request_id"]]
    target = request.model.site_service(request)["target"]["value"]
    # A single short sample rules out the entire cell. Screen the first
    # instant before propagating the rest of an otherwise impossible set.
    candidates =
      for row <- rows,
          id = row["asset_id"],
          r = ctx.requests[row["request_id"]],
          ready?(last[id], site, t, ctx),
          Enum.all?(r.resource_costs, fn {k, v} -> Map.get(balances[id], k, 0) >= v end) do
        session = ctx.sessions[{id, r.id}]
        [{v, _}] = SiteService.samples(r, ctx.assets[id], session, [t], ctx.state_at)
        {v, id, r, session, row}
      end

    passed = Enum.sum_by(candidates, &elem(&1, 0)) >= target

    ranked =
      if passed do
        for {first, id, r, session, row} <- candidates,
            values = [
              first
              | Enum.map(
                  SiteService.samples(r, ctx.assets[id], session, tl(ts), ctx.state_at),
                  &elem(&1, 0)
                )
            ],
            Enum.max(values) > 0 do
          {-Enum.min(values), id, row["id"], row, values}
        end
        |> Enum.sort()
        |> Enum.uniq_by(&elem(&1, 1))
      else
        []
      end

    if ranked != [] and
         covered?(Enum.zip_with(Enum.map(ranked, &elem(&1, 4)), &Enum.sum/1), target) do
      stage(
        ranked,
        t,
        t + d,
        target,
        List.duplicate(0.0, length(ts)),
        [],
        state,
        state,
        ctx.evaluate
      )
    else
      {:ok, state, [], passed}
    end
  end

  defp ready?(nil, _, _, _), do: true

  defp ready?({prior, stop}, site, t, ctx),
    do: t >= stop + max(ctx.separation, if(prior == site, do: 0, else: ctx.options.site_change_s))

  defp covered?(values, target), do: Enum.all?(values, &(&1 >= target))

  defp discard(cache, _), do: cache

  defp stage([], _, _, _, _, _, {:ok, a, _, c, cache}, {:ok, _, b, _, trial}, {_, rollback}) do
    # Work counters live outside the speculative state. Preserve the local
    # model evaluation count too, without carrying over route proofs.
    {:ok, {:ok, a, b, c, rollback.(cache, trial)}, [], true}
  end

  defp stage([{_, _, _, row, values} | rest], a, b, target, sum, chosen, initial, state, evaluate) do
    fixed = %{row | "starts_at_s" => a, "ends_at_s" => b}

    case Budget.time_stage("site_physical_trials", fn -> elem(evaluate, 0).(fixed, state) end) do
      {:cont, {:ok, _, [%{"reason" => "selected"} | _], _, _} = next} ->
        sum = Enum.zip_with(sum, values, &+/2)

        if covered?(sum, target),
          do: {:ok, next, [row | chosen], true},
          else: stage(rest, a, b, target, sum, [row | chosen], initial, next, evaluate)

      {:cont, {:ok, _, _, _, _} = next} ->
        # Skip expensive physical trials once even all remaining beams fall short.
        possible =
          Enum.reduce_while(rest, sum, fn {_, _, _, _, vs}, acc ->
            next = Enum.zip_with(acc, vs, &+/2)
            if covered?(next, target), do: {:halt, next}, else: {:cont, next}
          end)

        stage(
          if(covered?(possible, target), do: rest, else: []),
          a,
          b,
          target,
          sum,
          chosen,
          initial,
          next,
          evaluate
        )

      {:halt, error} ->
        error
    end
  end
end
