defmodule Orbital.MissionAnalysis.Scheduling.Contacts do
  @moduledoc """
  Chronological, non-preemptive allocation. A queued epoch is a lower bound:
  reserving a resource can only move another candidate later. Refresh every
  tie against the committed prefix before comparing scarcity.
  """
  alias Orbital.MissionAnalysis.Scheduling.{ContactPlan, Intervals}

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

    ctx = %{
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

    loop(q, ctx, initial)
  end

  defp loop(q, ctx, state) do
    if :gb_sets.is_empty(q) do
      {:ok, a, d, b, c} = state
      {:ok, a, d, b, Map.put(c, :site_search, {Enum.reverse(ctx.booked), ctx.counts})}
    else
      {t, _} = :gb_sets.smallest(q)
      {ready, q, ctx} = refresh(q, t, ctx, [])

      case Enum.sort_by(ready, & &1.key) do
        [] ->
          loop(q, ctx, state)

        [p | rest] ->
          q = Enum.reduce(rest, q, fn x, q -> :gb_sets.add({t, x.id}, q) end)
          reserve(p, q, ctx, state)
      end
    end
  end

  defp refresh(q, t, ctx, ready) do
    if :gb_sets.is_empty(q) or elem(:gb_sets.smallest(q), 0) > t do
      {ready, q, ctx}
    else
      {{_, id}, q} = :gb_sets.take_smallest(q)
      item = ctx.items[id]

      item = %{item | windows: Enum.drop_while(item.windows, &(&1.stop <= t))}
      ctx = put_in(ctx, [:items, id], item)

      case candidate(item, t, ctx) do
        nil ->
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
              [{a, _, _} | _] -> :gb_sets.add({a, id}, q)
            end

          refresh(q, t, put_in(ctx, [:items, id], next), ready)

        %{start: ^t} = p ->
          refresh(q, t, ctx, [p | ready])

        p ->
          refresh(:gb_sets.add({p.start, id}, q), t, ctx, ready)
      end
    end
  end

  defp candidate(item, t, ctx) do
    d = item.d
    {a, b, target} = hd(item.periods)
    extra = item.used >= target
    deadline = (item.last || a) + (d["max_gap_s"] || 0)

    if not extra or (d["max_gap_s"] != nil and deadline < b) do
      choices =
        for w <- item.windows,
            {start, stop, lane} = bounds(w, item, ctx, max(a, t), b),
            start + d["min_session_s"] <= stop do
          start = if extra, do: max(start, min(deadline, stop - d["min_session_s"])), else: start
          {start, -w.rate, w.asset, w.station, w.row["id"], stop, lane, w}
        end

      unless choices == [] do
        {start, _, _, _, _, stop, lane, w} = Enum.min(choices)
        count = MapSet.size(MapSet.new(choices, &{elem(&1, 2), elem(&1, 3)}))
        unit = if d["kind"] == "link_s", do: 1, else: w.rate
        length = max(d["min_session_s"], ceil((target - item.used) / unit))

        %{
          id: item.id,
          start: start,
          stop: min(stop, start + min(length, d["max_session_s"])),
          lane: lane,
          row: Map.put(w.row, :session_id, "contact:#{start}:#{w.row["id"]}"),
          w: w,
          scarcity: count,
          unit: unit,
          key: {-d["priority"], extra, count, stop, item.id}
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

  defp reserve(p, q, ctx, state) do
    item = ctx.items[p.id]
    terminal = ctx.plan["terminals"][p.w.station]
    minimum = item.d["min_session_s"]

    ctx =
      update_in(ctx, [:index, p.w.station], fn entries ->
        Enum.drop_while(entries, fn {_, w} -> w.stop <= p.start end)
      end)

    cap = protect(p, ctx, item, terminal)
    q = :gb_sets.add({p.start, p.id}, q)

    if cap < p.start + minimum do
      defer(p, cap + terminal["setup_s"] + terminal["teardown_s"], q, ctx, state)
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
        {a, b, target} <-
          Enum.take_while(other.periods, fn {a, _, _} -> a < p.stop + setup + teardown end),
        a != elem(hd(other.periods), 0) or other.used < target,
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
