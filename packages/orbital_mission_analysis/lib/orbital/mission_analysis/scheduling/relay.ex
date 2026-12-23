defmodule Orbital.MissionAnalysis.Scheduling.Relay do
  @moduledoc "Chronological, append-only variable-length relay scheduling."
  alias Orbital.MissionAnalysis.{Budget, Scheduling.Coverage, Scheduling.SiteService}

  def run(rows, ctx, {:ok, a, d, b, c}) do
    by_request = Enum.group_by(rows, & &1["request_id"])

    queue =
      Enum.reduce(ctx.requests, :gb_trees.empty(), fn {id, r}, q ->
        service = r.model.site_service(r)
        site = r.subject.id
        priority = ctx.options.sites[site]["priority"]

        item = %{
          request: r,
          site: site,
          priority: priority,
          coverage: service["coverage"],
          target: service["target"]["value"],
          pending: windows(Map.get(by_request, id, []), service["coverage"], r.duration_s),
          screened: false,
          passes: [],
          booked: [],
          bytes: 0
        }

        put(q, r.starts_at_s, item)
      end)

    stats =
      Map.merge(ctx.stats, %{
        "peak_curve_bytes" => 0,
        "screen_rejections" => [],
        "coverage" => %{}
      })

    loop(
      queue,
      {:ok, a, [], b, c},
      Map.merge(ctx, %{stats: stats, bytes: 0, last: %{}, seeded: d})
    )
  end

  defp put(q, t, item), do: :gb_trees.insert({t, -item.priority, item.site}, item, q)

  defp loop(q, state, ctx) do
    if :gb_trees.is_empty(q) do
      {:ok, a, _, b, c} = state
      decisions = ctx.history |> Map.values() |> Enum.sort(:desc) |> Enum.map(&elem(&1, 1))
      {:ok, a, decisions ++ ctx.seeded, b, Map.put(c, :site_search, ctx.stats)}
    else
      {{t, _, _}, item, q} = :gb_trees.take_smallest(q)
      {:ok, _, _, balances, _} = state
      {item, ctx} = prepare(item, ctx, t, balances)

      case seek(item, t, balances, ctx) do
        :done when item.pending != [] ->
          loop(put(q, hd(item.pending).start, item), state, ctx)

        :done ->
          result = Coverage.measure(item.coverage, item.booked, item.target)
          ctx = put_in(ctx, [:stats, "coverage", item.site], result)
          loop(q, state, %{ctx | bytes: ctx.bytes - item.bytes})

        {start, _, _} when start > t ->
          # Recheck the asset prefixes after any other sites at intervening epochs.
          loop(put(q, start, item), state, ctx)

        {start, need, eligible} ->
          with {:ok, {:ok, activities, attempts, balances, cache}, chosen} <-
                 stage(eligible, item, start, need, state, state, [], ctx) do
            tried = MapSet.new(attempts, & &1["opportunity_id"])
            passes = Enum.reject(item.passes, &MapSet.member?(tried, &1.id))
            next = %{item | passes: passes, booked: chosen ++ item.booked}
            ctx = ctx.record.(ctx, attempts, chosen, true)

            last =
              Enum.reduce(chosen, ctx.last, fn p, m ->
                Map.put(m, p.asset, {item.site, p.stop})
              end)

            loop(put(q, start, next), {:ok, activities, [], balances, cache}, %{ctx | last: last})
          end
      end
    end
  end

  defp windows(rows, c, duration) do
    for row <- rows,
        [a, b] <- c["intervals"],
        l = a + max(0, ceil(row["starts_at_s"] - a)),
        u = if(row["ends_at_s"] >= b, do: b, else: a + floor(row["ends_at_s"] - a)),
        u - l >= duration do
      %{start: l, origin: l, stop: u, asset: row["asset_id"], id: row["id"], row: row}
    end
    |> Enum.sort_by(&{&1.start, &1.asset, &1.id})
  end

  # An empty part of the opportunity union proves a lower bound on shortfall
  # before any trajectory query. The full screen also checks summed brightness.
  defp prepare(item, ctx, t, balances) do
    screen = ctx.options[:coverage_screen] && not item.screened

    impossible =
      screen &&
        Budget.time_stage("coverage_screen", fn ->
          not possible?(item.pending, item.coverage, nil)
        end)

    {due, pending} =
      cond do
        impossible -> {[], []}
        screen -> {item.pending, []}
        true -> Enum.split_while(item.pending, &(&1.start <= t))
      end

    active = Enum.filter(item.passes, &(&1.stop - t >= item.request.duration_s))

    curves =
      Budget.time_stage("coverage_curves", fn ->
        for p <- due, screen || (item.priority > 0 and available?(p, item, balances)) do
          r = item.request

          values =
            SiteService.samples(
              r,
              ctx.assets[p.asset],
              ctx.sessions[{p.asset, r.id}],
              SiteService.times(p.start, p.stop),
              ctx.state_at
            )

          tuple = List.to_tuple(Enum.map(values, &elem(&1, 0)))

          Map.merge(p, %{
            values: tuple,
            bytes: :erts_debug.flat_size(tuple) * :erlang.system_info(:wordsize)
          })
        end
      end)

    passes = active ++ curves
    bytes = Enum.sum_by(passes ++ item.booked, & &1.bytes)
    ctx = %{ctx | bytes: ctx.bytes + bytes - item.bytes}
    ctx = update_in(ctx, [:stats, "peak_curve_bytes"], &max(&1, ctx.bytes))
    item = %{item | pending: pending, passes: passes, bytes: bytes, screened: true}

    if impossible ||
         (screen &&
            Budget.time_stage("coverage_screen", fn ->
              not possible?(passes, item.coverage, item.target)
            end)) do
      {%{item | passes: []}, update_in(ctx, [:stats, "screen_rejections"], &[item.site | &1])}
    else
      {item, ctx}
    end
  end

  defp available?(p, item, balances),
    do:
      Enum.all?(item.request.resource_costs, fn {k, v} ->
        Map.get(balances[p.asset], k, 0) >= v
      end)

  @doc "Optimistic endpoint test on discovered, grid-aligned pass curves. Ignores resource contention."
  def possible?(passes, c, target) do
    {total, longest} =
      Enum.reduce(c["intervals"], {0, 0}, fn [a, b], {total, longest} ->
        {total, longest, _} =
          Enum.reduce_while(0..(ceil(b - a) - 1), {total, longest, 0}, fn i, {sum, peak, run} ->
            t = a + i
            active = Enum.filter(passes, &(&1.start <= t and &1.stop > t))

            if (is_nil(target) and active != []) or
                 (not is_nil(target) and
                    Coverage.enough?(Enum.uniq_by(active, & &1.asset), t, target)) do
              {:cont, {sum, peak, 0}}
            else
              d = min(1, b - t)
              result = {sum + d, max(peak, run + d), run + d}

              if sum + d > c["max_shortfall_s"] or
                   (c["max_gap_s"] != :null and run + d > c["max_gap_s"]),
                 do: {:halt, result},
                 else: {:cont, result}
            end
          end)

        {total, longest}
      end)

    total <= c["max_shortfall_s"] and (c["max_gap_s"] == :null or longest <= c["max_gap_s"])
  end

  defp seek(item, t, balances, ctx) do
    candidates =
      for p <- item.passes,
          p.stop - t >= item.request.duration_s,
          available?(p, item, balances) do
        ready =
          case ctx.last[p.asset] do
            nil ->
              p.start

            {prior, stop} ->
              stop +
                max(
                  ctx.separation,
                  if(prior == item.site, do: 0, else: ctx.options.site_change_s)
                )
          end

        %{p | start: p.origin + max(0, ceil(max(t, ready) - p.origin))}
      end

    candidates
    |> Enum.filter(&(&1.stop - &1.start >= item.request.duration_s))
    |> Enum.sort_by(& &1.start)
    |> scan([], t, item)
  end

  # Stop at the next arrival so a later candidate cannot jump the global queue.
  defp scan(_, _, t, %{pending: [p | _]}) when t >= p.start, do: :done
  defp scan([], [], _, _), do: :done
  defp scan([p | _] = waiting, [], t, item) when p.start > t, do: scan(waiting, [], p.start, item)

  defp scan(waiting, active, t, item) do
    {new, waiting} = Enum.split_while(waiting, &(&1.start <= t))
    active = Enum.filter(new ++ active, &(&1.stop - t >= item.request.duration_s))
    v = item.coverage["handover_overlap_s"]

    need =
      cond do
        active == [] ->
          nil

        not Coverage.enough?(item.booked, t, item.target) ->
          t

        v > 0 and Enum.any?(item.booked, &(&1.stop == t + v)) and
            not Coverage.enough?(item.booked, t + v, item.target) ->
          t + v

        true ->
          nil
      end

    if need && Enum.any?(item.coverage["intervals"], fn [a, b] -> t >= a and need < b end) do
      candidates = active |> Enum.filter(&(&1.stop > need)) |> Enum.uniq_by(& &1.asset)

      if sufficient?(candidates ++ item.booked, t, need, item.target) do
        {t, need, candidates}
      else
        scan(waiting, active, t + 1, item)
      end
    else
      scan(waiting, active, t + 1, item)
    end
  end

  # When looking ahead, exclude every simultaneous departure from the
  # incoming set throughout the overlap, including the step after the switch.
  defp sufficient?(ps, t, need, target) do
    continuing = Enum.filter(ps, &(&1.stop > need))
    Enum.all?(0..round(need - t), &Coverage.enough?(continuing, t + &1, target))
  end

  defp stage(pool, item, t, need, original, state, chosen, ctx) do
    base = chosen ++ item.booked

    cond do
      sufficient?(base, t, need, item.target) ->
        {:ok, state, chosen}

      not sufficient?(pool ++ base, t, need, item.target) ->
        {:ok, a, _, b, c} = original
        {:ok, _, d, _, trial} = state
        {:ok, {:ok, a, d, b, elem(ctx.evaluate, 1).(c, trial)}, []}

      true ->
        p =
          Enum.min_by(pool, fn p ->
            reach = reach([p | base], need, p.stop, item.target)
            {x, y} = Coverage.pair(p, min(reach, p.origin + tuple_size(p.values) - 2))
            {-reach, -min(x, y), p.asset, p.id}
          end)

        pool = List.delete(pool, p)
        p = %{p | start: t}

        case trial(p, state, ctx, ceil(item.request.duration_s)) do
          {:accepted, next, pass} ->
            stage(
              pool,
              item,
              t,
              need,
              original,
              next,
              [pass | chosen],
              ctx
            )

          {:refused, next} ->
            stage(pool, item, t, need, original, next, chosen, ctx)

          {:error, _} = error ->
            error
        end
    end
  end

  defp reach(ps, t, b, x) do
    if t < b and Coverage.enough?(ps, t, x), do: reach(ps, t + 1, b, x), else: min(t, b)
  end

  # The fallback is a second physical trial against the same committed
  # prefix. It cannot change the start or consume a second opportunity.
  defp trial(p, {:ok, a, d, b, cache}, ctx, minimum) do
    cache =
      if cache[:route_screens] && p.stop > p.start + minimum,
        do: Map.put(cache, :relay_retry, %{}),
        else: cache

    case attempt(p, {:ok, a, d, b, cache}, ctx, minimum) do
      {:accepted, next, pass} -> {:accepted, clear_retry(next), pass}
      {:refused, next} -> {:refused, clear_retry(next)}
      error -> error
    end
  end

  defp clear_retry({:ok, a, d, b, cache}), do: {:ok, a, d, b, Map.delete(cache, :relay_retry)}

  defp attempt(p, state, ctx, minimum) do
    row = Map.merge(p.row, %{"starts_at_s" => p.start, "ends_at_s" => p.stop, :relay => true})

    case Budget.time_stage("site_physical_trials", fn -> elem(ctx.evaluate, 0).(row, state) end) do
      {:cont, {:ok, _, [%{"reason" => "selected"} | _], _, _} = next} ->
        {:accepted, next, p}

      {:cont, next} when p.stop > p.start + minimum ->
        attempt(%{p | stop: p.start + minimum}, next, ctx, minimum)

      {:cont, next} ->
        {:refused, next}

      {:halt, error} ->
        error
    end
  end
end
