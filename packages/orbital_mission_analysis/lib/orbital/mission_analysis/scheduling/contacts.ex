defmodule Orbital.MissionAnalysis.Scheduling.Contacts do
  @moduledoc """
  Chronological, non-preemptive allocation. A queued epoch is a lower bound.
  Refresh ties against the committed prefix. A delivery without enough
  data sleeps until a capture on its spacecraft makes a new trial useful.
  """
  alias Orbital.MissionAnalysis.Scheduling.{
    Captures,
    ContactPlan,
    Intervals,
    Inventory,
    SharedDemand
  }

  def run(rows, requests, sessions, policy, separation, initial, evaluate) do
    windows = Enum.group_by(rows, & &1["request_id"])

    items =
      for {id, d} <- policy.plan["demands"], into: %{} do
        options =
          for member <- d["members"],
              row <- Map.get(windows, member, []),
              asset = row["asset_id"],
              asset in d["assets"] do
            station = requests[member].subject.id
            t = policy.plan["terminals"][station]

            %{
              row: row,
              model: requests[member].model,
              asset: asset,
              station: station,
              rate: requests[member].model.contact_rate(Map.fetch!(sessions, {asset, member})),
              start: max(ceil(row["starts_at_s"]), policy.start + t["setup_s"]),
              stop: min(floor(row["ends_at_s"]), policy.stop - t["teardown_s"])
            }
          end

        {id,
         %{
           id: id,
           d: d,
           windows: Enum.sort_by(options, & &1.stop),
           periods: ContactPlan.periods(d),
           last: nil,
           used: 0,
           blocked: %{},
           retries: %{},
           pending: MapSet.new()
         }}
      end

    lanes =
      Map.new(policy.plan["terminals"], fn {id, t} ->
        {id, Map.new(1..min(t["antennas"], map_size(policy.plan["assets"])), &{&1, policy.start})}
      end)

    index =
      for {id, item} <- items, w <- item.windows, reduce: %{} do
        acc -> Map.update(acc, w.station, [{id, w}], &[{id, w} | &1])
      end

    {:ok, _, _, balances, _} = initial
    captures = Captures.prepare(policy, rows, requests, separation, balances)

    ctx = %{
      captures: captures,
      plan: policy.plan,
      items: items,
      lanes: lanes,
      horizon_start: policy.start,
      assets: %{},
      separation: separation,
      index:
        Map.new(index, fn {station, entries} ->
          {station, Enum.sort_by(entries, fn {_, w} -> w.start end)}
        end),
      booked: [],
      sample: policy.sample,
      counts: %{"refusals" => 0, "retries" => 0},
      evaluate: evaluate
    }

    q =
      Enum.reduce(items, :gb_sets.empty(), fn {id, item}, q ->
        :gb_sets.add({trunc(item.d["starts_at_s"]), id}, q)
      end)

    if captures do
      q = Enum.reduce(captures.proposals, q, fn {id, p}, q -> :gb_sets.add({p.start, id}, q) end)

      counts =
        Map.merge(ctx.counts, %{
          "capture_reassignments" => 0,
          "capacity_trimmed" => captures.trimmed,
          "capture_caps" => 0,
          "capture_guard_refusals" => 0,
          "capture_trials" => 0,
          "capture_refusals" => 0,
          "proposed" => map_size(captures.proposals),
          "skipped" => length(captures.skipped)
        })

      loop(q, %{ctx | counts: counts}, initial)
    else
      loop(q, ctx, initial)
    end
  end

  defp loop(q, ctx, state) do
    if :gb_sets.is_empty(q) do
      {:ok, a, d, b, c} = state
      {result, d} = Captures.finish(ctx.captures, Enum.reverse(ctx.booked), ctx.counts, d)
      {:ok, a, d, b, Map.put(c, :site_search, result)}
    else
      {t, _} = :gb_sets.smallest(q)
      {ready, q, ctx} = refresh(q, t, ctx, [])

      case Enum.sort_by(ready, & &1.key) do
        [] ->
          loop(q, ctx, state)

        [p | rest] ->
          q = Enum.reduce(rest, q, fn x, q -> :gb_sets.add({x.start, x.id}, q) end)
          reserve(p, q, ctx, state)
      end
    end
  end

  defp refresh(q, t, ctx, ready) do
    if :gb_sets.is_empty(q) or elem(:gb_sets.smallest(q), 0) > t do
      {ready, q, ctx}
    else
      {{epoch, id}, q} = :gb_sets.take_smallest(q)
      refresh_item(id, q, epoch, ctx, ready)
    end
  end

  defp refresh_item({:capture, _} = id, q, t, ctx, ready),
    do: refresh(q, t, ctx, [ctx.captures.proposals[id] | ready])

  defp refresh_item(id, q, t, ctx, ready) do
    item = ctx.items[id]

    item = %{item | windows: Enum.drop_while(item.windows, &(&1.stop <= t))}
    ctx = put_in(ctx, [:items, id], item)

    if elem(hd(item.periods), 1) <= t do
      advance(item, id, q, t, ctx, ready)
    else
      case candidate(item, t, ctx) do
        nil when ctx.captures != nil and item.windows != [] and item.periods != [] ->
          {_, period_end, target} = hd(item.periods)

          if (target == :inventory or item.used < target or item.d["max_gap_s"] != nil) and
               Enum.any?(item.windows, fn w ->
                 not stocked?(ctx, w, item.d) and w.start < period_end
               end) do
            refresh(q, t, update_in(ctx.captures.sleeping, &MapSet.put(&1, id)), ready)
          else
            advance(item, id, q, t, ctx, ready)
          end

        nil ->
          advance(item, id, q, t, ctx, ready)

        %{start: ^t} = p ->
          refresh(q, t, ctx, [p | ready])

        p ->
          refresh(:gb_sets.add({p.start, id}, q), t, ctx, ready)
      end
    end
  end

  defp advance(item, id, q, t, ctx, ready) do
    next = %{
      item
      | periods: tl(item.periods),
        used: 0,
        blocked: %{},
        retries: %{},
        pending: MapSet.new()
    }

    q =
      case next.periods do
        [] -> q
        [{a, _, _} | _] -> :gb_sets.add({max(t, a), id}, q)
      end

    refresh(q, t, put_in(ctx, [:items, id], next), ready)
  end

  defp stocked?(%{captures: nil}, _, _), do: true

  defp stocked?(ctx, w, d),
    do: ctx.captures.inventory[w.asset].bits >= w.rate * d["min_session_s"]

  defp candidate(item, t, ctx) do
    d = item.d
    {a, b, target} = hd(item.periods)
    extra = target != :inventory and item.used >= target
    deadline = (item.last || a) + (d["max_gap_s"] || 0)

    if not extra or (d["max_gap_s"] != nil and deadline < b) do
      choices =
        for w <- item.windows,
            stocked?(ctx, w, d),
            {start, stop, lane} = bounds(w, item, ctx, max(a, t), b),
            start + d["min_session_s"] <= stop do
          start = if extra, do: max(start, min(deadline, stop - d["min_session_s"])), else: start
          {start, -w.rate, w.asset, w.station, w.row["id"], stop, lane, w}
        end

      unless choices == [] do
        {start, _, _, _, _, stop, lane, w} = Enum.min(choices)
        count = MapSet.size(MapSet.new(choices, &{elem(&1, 2), elem(&1, 3)}))
        unit = if d["kind"] == "link_s", do: 1, else: w.rate

        length =
          if target == :inventory,
            do: d["max_session_s"],
            else: max(d["min_session_s"], ceil((target - item.used) / unit))

        {length, deadline} =
          if ctx.captures do
            inv = ctx.captures.inventory[w.asset]
            {min(length, floor(inv.bits / w.rate)), Inventory.deadline(inv)}
          else
            {length, :null}
          end

        %{
          id: item.id,
          start: start,
          stop: min(stop, start + min(length, d["max_session_s"])),
          lane: lane,
          row: Map.put(w.row, :session_id, "contact:#{start}:#{w.row["id"]}"),
          w: w,
          scarcity: count,
          unit: unit,
          key: {-d["priority"], deadline, extra, count, stop, item.id}
        }
      end
    end
  end

  defp bounds(w, item, ctx, a, b) do
    station = w.station

    {lane, free} =
      Enum.min_by(ctx.lanes[station], fn {lane, time} ->
        {max(a, time + ctx.plan["terminals"][station]["setup_s"]), lane}
      end)

    asset =
      case ctx.assets[w.asset] do
        nil ->
          a

        {end_s, last} ->
          ceil(
            end_s +
              max(
                ctx.separation,
                if(last == station, do: 0, else: ctx.plan["assets"][w.asset]["handover_s"])
              )
          )
      end

    asset =
      case ctx.captures && ctx.captures.last_capture[w.asset] do
        nil -> asset
        stop -> max(asset, ceil(stop + ctx.separation))
      end

    demand = if item.last, do: item.last + item.d["min_gap_s"], else: a

    start =
      Enum.max([
        a,
        w.start,
        free + ctx.plan["terminals"][station]["setup_s"],
        asset,
        demand,
        Map.get(item.blocked, w.row["id"], a)
      ])

    lane =
      Enum.reduce(ctx.lanes[station], lane, fn {id, time}, best ->
        if time + ctx.plan["terminals"][station]["setup_s"] <= start,
          do: min(best, id),
          else: best
      end)

    {start, min(w.stop, b), lane}
  end

  defp reserve(%{id: {:capture, _}} = p, q, ctx, {:ok, a, d, b, cache} = state) do
    ctx = update_in(ctx.captures.pending[p.asset], &List.delete(&1, p))
    inv = ctx.captures.inventory[p.asset]

    protected =
      Enum.any?(inv.spec.demands, fn id ->
        item = ctx.items[id]

        item.d["kind"] == "delivery" and item.d["priority"] > p.priority and item.periods != [] and
          Enum.any?(item.windows, fn w ->
            {start, stop, _} = bounds(w, item, ctx, ceil(p.start), elem(hd(item.periods), 1))

            w.asset == p.asset and stocked?(ctx, w, item.d) and
              start < p.stop + ctx.captures.guard and
              start + item.d["min_session_s"] <= stop
          end)
      end)

    if protected do
      decision = %{
        SharedDemand.skipped_decision(p.row)
        | "reason" => "protected_playback"
      }

      refused_capture(
        p,
        q,
        update_in(ctx.counts["capture_guard_refusals"], &(&1 + 1)),
        {:ok, a, [decision | d], b, cache}
      )
    else
      ctx = update_in(ctx.counts["capture_trials"], &(&1 + 1))

      case Intervals.attempt(p, state, ctx.evaluate, p.stop - p.start, "capture_physical_trials") do
        {:accepted, {:ok, [act | _], _, _, _} = next, _} ->
          ctx = put_in(ctx.captures.inventory[p.asset], Inventory.capture(inv, act, p.priority))
          ctx = put_in(ctx.captures.last_capture[p.asset], p.stop)

          {q, ctx} =
            Enum.reduce(inv.spec.demands, {q, ctx}, fn id, {q, ctx} ->
              if MapSet.member?(ctx.captures.sleeping, id) do
                {:gb_sets.add({ceil(p.start), id}, q),
                 update_in(ctx.captures.sleeping, &MapSet.delete(&1, id))}
              else
                {q, ctx}
              end
            end)

          loop(q, ctx, next)

        {:refused, next} ->
          refused_capture(p, q, update_in(ctx.counts["capture_refusals"], &(&1 + 1)), next)

        error ->
          error
      end
    end
  end

  defp reserve(p, q, ctx, state) do
    item = ctx.items[p.id]
    terminal = ctx.plan["terminals"][p.w.station]
    minimum = item.d["min_session_s"]

    ctx =
      update_in(ctx, [:index, p.w.station], fn entries ->
        Enum.drop_while(entries, fn {_, w} -> w.stop <= p.start end)
      end)

    lane_cap = protect(p, ctx, item, terminal)
    cap = Captures.cap(ctx.captures, p, item.d["priority"], lane_cap)
    ctx = if cap < lane_cap, do: update_in(ctx.counts["capture_caps"], &(&1 + 1)), else: ctx
    q = :gb_sets.add({p.start, p.id}, q)

    if cap < p.start + minimum do
      retry =
        if cap < lane_cap,
          do: max(p.start + 1, cap + ctx.captures.guard + 1),
          else: cap + terminal["setup_s"] + terminal["teardown_s"]

      defer(p, retry, q, ctx, state)
    else
      id = p.w.row["id"]

      ctx =
        if MapSet.member?(item.pending, id) do
          update_in(ctx, [:counts, "retries"], &(&1 + 1))
        else
          ctx
        end

      case attempt(%{p | stop: cap}, ctx, state, minimum) do
        {:accepted, {:ok, [act | _], _, _, _} = next, chosen, samples} ->
          u = chosen.stop
          len = u - p.start

          entry = %{
            "activity_id" => act["id"],
            "samples" => samples,
            "min_margin_db" => Enum.min(Enum.map(samples, & &1["margin_db"])),
            "demand_id" => p.id,
            "request_id" => p.row["request_id"],
            "asset_id" => p.w.asset,
            "terminal_id" => p.w.station,
            "lane" => p.lane,
            "starts_at_s" => p.start,
            "ends_at_s" => u,
            "setup_from_s" => p.start - terminal["setup_s"],
            "teardown_to_s" => u + terminal["teardown_s"],
            "rate_bit_s" => p.w.rate,
            "volume_bit" => len * p.w.rate,
            "scarcity" => p.scarcity
          }

          ctx =
            ctx
            |> update_in([:lanes, p.w.station], fn lanes ->
              # Only materialise the first unused lane. Setup and teardown
              # can overlap other reservations for the very same spacecraft.
              lanes = Map.put(lanes, p.lane, entry["teardown_to_s"])

              if p.lane == map_size(lanes) and p.lane < terminal["antennas"],
                do: Map.put(lanes, p.lane + 1, ctx.horizon_start),
                else: lanes
            end)
            |> put_in([:assets, p.w.asset], {u, p.w.station})
            |> put_in([:items, p.id], %{
              item
              | last: u,
                used: item.used + len * p.unit,
                blocked: Map.delete(item.blocked, id),
                pending: MapSet.delete(item.pending, id)
            })

          ctx =
            if ctx.captures,
              do: update_in(ctx.captures.inventory[p.w.asset], &Inventory.playback(&1, entry)),
              else: ctx

          loop(q, %{ctx | booked: [entry | ctx.booked]}, next)

        {:refused, next, earliest} ->
          n = Map.get(item.retries, id, 0) + 1

          ctx =
            ctx
            |> update_in([:counts, "refusals"], &(&1 + 1))
            |> put_in([:items, p.id, :retries, id], n)
            |> update_in([:items, p.id, :pending], &MapSet.put(&1, id))

          retry_at =
            if n > ctx.plan["max_retries"],
              do: p.w.stop,
              else: max(earliest, p.start + ctx.plan["retry_step_s"])

          defer(p, retry_at, q, ctx, next)

        error ->
          error
      end
    end
  end

  defp refused_capture(p, q, ctx, {:ok, _, _, balances, _} = state) do
    case Captures.reassign(ctx.captures, p, balances, ctx.assets, ctx.separation) do
      nil ->
        loop(q, ctx, state)

      {next, captures} ->
        counts =
          ctx.counts
          |> Map.update!("capture_reassignments", &(&1 + 1))
          |> Map.update!("proposed", &(&1 + 1))
          |> Map.update!("skipped", &(&1 - 1))

        loop(
          :gb_sets.add({next.start, next.id}, q),
          %{ctx | counts: counts, captures: captures},
          state
        )
    end
  end

  # Probe the minimum endpoint too, so a shorter physical fallback always
  # has evidence even when it falls between two regular RF samples.
  defp attempt(p, ctx, state, minimum) do
    step = ctx.plan["sample_step_s"]
    times = Enum.to_list(p.start..(p.stop - 1)//step) ++ [p.stop]

    times =
      if rem(minimum, step) == 0 or p.start + minimum == p.stop,
        do: times,
        else: Enum.sort([p.start + minimum | times])

    {samples, failed} =
      Enum.reduce_while(times, {[], nil}, fn t, {acc, _} ->
        case ctx.sample.(p.w, t) do
          :ineligible -> {:halt, {acc, t}}
          sample -> {:cont, {[Map.put(sample, "epoch_s", t) | acc], nil}}
        end
      end)

    if samples == [] or hd(samples)["epoch_s"] < p.start + minimum do
      {:refused, state, failed + 1}
    else
      capped = %{p | stop: hd(samples)["epoch_s"]}

      case Intervals.attempt(capped, state, ctx.evaluate, minimum, "contact_physical_trials") do
        {:accepted, next, chosen} ->
          trace =
            for s <- Enum.reverse(samples),
                t = s["epoch_s"],
                t == chosen.stop or (t < chosen.stop and rem(t - p.start, step) == 0),
                do: s

          {:accepted, next, chosen, trace}

        {:refused, next} ->
          {:refused, next, if(failed, do: failed + 1, else: p.start)}

        error ->
          error
      end
    end
  end

  defp defer(p, t, q, ctx, state),
    do: loop(q, put_in(ctx, [:items, p.id, :blocked, p.row["id"]], t), state)

  # Protect a higher-priority rise only if our lane is the last one
  # available for its setup. Later periods have not yet spent their quota.
  defp protect(p, ctx, item, terminal) do
    setup = terminal["setup_s"]
    teardown = terminal["teardown_s"]
    lanes = ctx.lanes[p.w.station]

    nearby =
      Stream.take_while(ctx.index[p.w.station], fn {_, w} ->
        w.start < p.stop + setup + teardown
      end)

    for {id, w} <- nearby,
        w.stop > p.start,
        other = ctx.items[id],
        other.d["priority"] > item.d["priority"],
        stocked?(ctx, w, other.d),
        {a, b, target} <-
          Enum.take_while(other.periods, fn {a, _, _} -> a < p.stop + setup + teardown end),
        target == :inventory or a != elem(hd(other.periods), 0) or other.used < target,
        {start, stop, _} = bounds(w, other, ctx, max(a, p.start), b),
        start > p.start and start + other.d["min_session_s"] <= stop,
        Intervals.overlap?(p.start - setup, p.stop + teardown, start - setup, stop + teardown),
        map_size(lanes) == terminal["antennas"],
        Enum.count(lanes, fn {_, free} -> free <= start - setup end) == 1,
        reduce: p.stop do
      cap -> min(cap, start - setup - teardown)
    end
  end
end
