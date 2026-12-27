defmodule Orbital.Contacts.Network do
  @moduledoc """
  Terminal assignment, snapshot paths and bundle delivery over directed rate
  segments. Times are seconds on a common axis. Intervals are half-open.
  At each change time, apply all changes and repeatedly make the highest
  scoring feasible link, preferring smaller ids on ties. Optical candidates
  defer geometry columns and budgets until their rate ceilings can compete.
  Plans are immutable and shareable. Deferred plans retain the source tracks.
  See the package README for assignment, light-time and booking conventions.
  """
  alias Orbital.Contacts.Network.Native
  alias Orbital.Link.{Optical, ContactCapacity}
  alias Orbital.Link.Optical.Cloud

  @empty {<<>>, <<>>, <<>>, <<>>}
  @doc "Geometry columns needed by one optical model or a directional model tuple."
  def columns(models) do
    {ab, ba} = directions(models)
    Enum.uniq(columns(ab, :ab) ++ columns(ba, :ba))
  end

  defp columns(nil, _), do: []
  defp columns(m, d), do: Optical.columns(m, d)
  defp directions({a, b}), do: {a, b}
  defp directions(m), do: {m, m}

  @doc """
  Turn deferred fleet scans into optical candidates. Supply one prepared
  model, an {ab, ba} tuple or a function of the ordered pair returning either.
  The optional observer receives {gather ticks, budget ticks, rows, windows}.
  """
  def optical(scans, models, opts \\ []) do
    observe = Keyword.validate!(opts, [:observe])[:observe]

    candidates(scans, models, nil, observe)
  end

  @doc """
  Build directed optical service at nominal rate times site clear probability.
  Pass {downlink, uplink} models (nil disables a direction) or a pair function,
  and a map from station id to ordered {start_s, end_s, probability} intervals.
  Accepts gathered scans or deferred gateway scans.
  """
  def gateways(scans, models, schedules, opts \\ []) do
    observe = Keyword.validate!(opts, [:observe])[:observe]

    schedules =
      Map.new(schedules, fn {key, rows} ->
        rows = Cloud.intervals(rows)
        {key, {rows, Enum.reduce(rows, 0.0, fn {_, _, p}, acc -> max(p, acc) end)}}
      end)

    candidates(scans, models, schedules, observe)
  end

  defp ceiling(nil, _), do: 0.0
  defp ceiling(m, p), do: m.max_rate_bps * p

  defp candidates(scans, models, schedules, observe) do
    Stream.map(scans, fn {{a, b} = pair, source} ->
      {ab, ba} = directions(if is_function(models, 1), do: models.(pair), else: models)
      {schedule, p} = if schedules, do: Map.fetch!(schedules, b), else: {nil, 1.0}
      id = "optical:#{byte_size(a)}:#{a}:#{b}"

      service = fn scan ->
        {budget(ab, scan, :ab, :light_ab_s, schedule),
         budget(ba, scan, :ba, :light_ba_s, schedule)}
      end

      case source do
        %{intervals: intervals, gather: gather} ->
          resolve = fn spans ->
            t = System.monotonic_time()
            scan = gather.(spans)
            u = System.monotonic_time()

            windows =
              for {s, e} <- spans,
                  do: %{start_s: s, end_s: e, usable_start_s: s, status: :acquired}

            scan = Map.put(scan, :windows, windows)
            {x, y} = service.(scan)

            if observe,
              do: observe.({u - t, System.monotonic_time() - u, scan.count, length(spans)})

            {x, y}
          end

          {id, a, b, :optical, {intervals, ceiling(ab, p), ceiling(ba, p)}, resolve}

        %{windows: _} ->
          {x, y} = service.(source)
          {id, a, b, :optical, x, y}
      end
    end)
  end

  @doc "Materialize all optical windows, e.g. before discarding a chunk of tracks."
  def resolve({id, a, b, :optical, {buf, _, _}, resolve}) when is_function(resolve, 1) do
    spans = for <<s::float-native, e::float-native <- buf>>, s < e, do: {s, e}
    {x, y} = if spans == [], do: {@empty, @empty}, else: resolve.(spans)
    {id, a, b, :optical, x, y}
  end

  def resolve(link), do: link

  defp budget(nil, _, _, _, _), do: @empty

  defp budget(model, scan, dir, light, schedule) do
    pass = Optical.evaluate(model, scan, direction: dir)
    rows = for w <- pass.windows, s <- w.segments, do: segment(s)
    rows = if schedule, do: Cloud.weight(rows, schedule), else: rows
    Native.pack(rows, scan.columns.time_s, Map.fetch!(scan.columns, light))
  end

  defp segment(s), do: {s["starts_at_s"], s["ends_at_s"], s["information_rate_bps"]}

  @doc "Build a directed RF link from a bound pass or point budget and caller light time or range."
  def rf(contact, opts \\ []) do
    opts = Keyword.validate!(opts, [:light_s, :range_km])
    ev = ContactCapacity.evidence(contact) || raise ArgumentError, "RF capacity evidence required"
    b = ev["contact_binding"]
    range = opts[:range_km] || get_in(ev, ["geometry", "slant_range", "value"])

    light =
      opts[:light_s] || (range && range / 299_792.458) ||
        raise ArgumentError, "RF light time or range required"

    rows =
      case ev do
        %{"segments" => segments} -> Enum.map(segments, &segment/1)
        _ -> [{b["starts_at_s"], b["ends_at_s"], ContactCapacity.rate_bps(ev)}]
      end

    link(
      b["contact_id"],
      b["spacecraft_id"],
      b["ground_station_id"],
      :rf,
      for({s, e, r} <- rows, r > 0, do: {s, e, r, light})
    )
  end

  @doc "Make a link from ordered {start_s, end_s, bps, light_s} segments in each direction."
  def link(id, a, b, kind, forward, reverse \\ []) when kind in [:rf, :optical] do
    {id, a, b, kind, pack(forward), pack(reverse)}
  end

  defp pack([]), do: @empty

  defp pack(rows) do
    for i <- 0..3 do
      for row <- rows, into: <<>>, do: <<elem(row, i)::float-native>>
    end
    |> List.to_tuple()
  end

  @doc """
  Assign links given a map of node ids to %{optical: count, rf: count}.
  Missing pools have zero capacity. The optional :fixed list contains allowed
  optical pairs. Weights are keyed by link id. Set `:concurrency` to evaluate
  contenders in parallel. The optional `:observe` callback receives
  {group count, elapsed native ticks} for each resolution batch.
  """
  def assign(links, terminals, opts \\ []) do
    opts =
      Keyword.validate!(opts, [
        :fixed,
        :observe,
        concurrency: 1,
        weights: %{},
        classes: %{},
        acquisition_s: 0,
        rf_acquisition_s: 0,
        bonus_ratio: 0,
        bonus_bps: 0,
        switch_penalty_bps: 0
      ])

    allow = if pairs = opts[:fixed], do: MapSet.new(pairs)
    nodes = Map.keys(terminals) |> Enum.sort()
    index = indices(nodes)

    # Pool identity is local to a node and independent of the routing graph.
    names =
      [
        :optical,
        :rf
        | Enum.flat_map(opts[:classes], fn {_, {a, b}} when is_atom(a) and is_atom(b) ->
            [a, b]
          end)
      ]
      |> Enum.uniq()

    classes = Map.new(Enum.with_index(names))
    limits = for id <- nodes, name <- names, do: Map.get(terminals[id], name, 0)

    pool = fn node, name ->
      Map.fetch!(index, node) * length(names) + Map.fetch!(classes, name)
    end

    links = Enum.sort_by(links, &elem(&1, 0))
    ids = indices(Enum.map(links, &elem(&1, 0)))

    input =
      for {id, a, b, kind, x, y} <- links do
        allowed =
          is_nil(allow) or kind == :rf or MapSet.member?(allow, {a, b}) or
            MapSet.member?(allow, {b, a})

        weight = if allowed, do: Map.get(opts[:weights], id, 1), else: 0

        {ab, ba, bounds} =
          if is_function(y, 1), do: {@empty, @empty, x}, else: {x, y, {<<>>, 0.0, 0.0}}

        {left, right} = Map.get(opts[:classes], id, {kind, kind})

        {{Map.fetch!(index, a), Map.fetch!(index, b)}, {pool.(a, left), pool.(b, right)},
         kind == :rf, ab, ba, weight * 1.0, bounds}
      end

    policy =
      for k <- [:acquisition_s, :rf_acquisition_s, :bonus_ratio, :bonus_bps, :switch_penalty_bps],
          do: 1.0 * opts[k]

    k = opts[:concurrency]
    unless is_integer(k) and k > 0, do: raise(ArgumentError, "positive concurrency required")
    resolvers = for {_, _, _, _, _, f} <- links, do: if(is_function(f, 1), do: f)
    resolvers = List.to_tuple(resolvers)
    session = Native.assign(input, {length(nodes), limits}, List.to_tuple(policy))
    {ref, events, segments} = advance(session, [], resolvers, k, opts[:observe])
    meta = for {id, a, b, kind, _, _} <- links, do: {id, a, b, kind}

    %{
      ref: ref,
      resolvers: resolvers,
      nodes: List.to_tuple(nodes),
      index: index,
      links: List.to_tuple(meta),
      ids: ids,
      event_count: events,
      segment_count: segments
    }
  end

  defp advance(session, rows, resolvers, k, observe) do
    case Native.advance(session, rows, if(k == 1, do: 1, else: k * 4)) do
      {[], result} ->
        result

      {requests, nil} ->
        t = System.monotonic_time()
        jobs = for {i, spans} <- requests, do: {elem(resolvers, i), spans}
        run = fn {f, spans} -> f.(spans) end

        supplied =
          if k == 1 or length(jobs) == 1 do
            Enum.map(jobs, run)
          else
            Task.async_stream(jobs, run, max_concurrency: k, timeout: :infinity)
            |> Enum.map(fn {:ok, row} -> row end)
          end

        if observe, do: observe.({length(jobs), System.monotonic_time() - t})
        advance(session, supplied, resolvers, k, observe)
    end
  end

  defp indices(ids) do
    map = ids |> Enum.with_index() |> Map.new()

    unless map_size(map) == length(ids) and Enum.all?(ids, &(is_binary(&1) and &1 != "")),
      do: raise(ArgumentError, "distinct nonempty string ids required")

    map
  end

  @doc "Assigned rate intervals for a named link."
  def segments(plan, id, direction \\ :ab) when direction in [:ab, :ba],
    do: Native.assigned(plan.ref, Map.fetch!(plan.ids, id), if(direction == :ab, do: 0, else: 1))

  @doc "Stream terminal events, releasing terminals before simultaneous makes."
  def timeline(plan) do
    0..(plan.event_count - 1)//1024
    |> Stream.flat_map(fn offset ->
      for {t, e, i} <- Native.timeline(plan.ref, offset, 1024) do
        {id, a, b, kind} = elem(plan.links, i)

        {event, cause} =
          elem(
            {{:break, :service_end}, {:break, :preempted}, {:make, :selected},
             {:acquired, :ready}},
            e
          )

        %{time_s: t, event: event, cause: cause, id: id, a: a, b: b, kind: kind}
      end
    end)
  end

  @doc """
  Batch reverse searches over increasing epochs. :metric is :latency or
  :widest (then minimum latency). Read the 32-byte results with at/3.
  """
  def snapshots(plan, epochs, sinks, opts \\ []) do
    opts = Keyword.validate!(opts, [:sources, metric: :latency, processing_s: 0])
    sources = opts[:sources] || Tuple.to_list(plan.nodes)
    times = for t <- epochs, into: <<>>, do: <<t::float-native>>
    {data, _} = search(plan, times, sinks, sources, opts, false)

    %{
      data: data,
      sources: indices(sources),
      plan: plan,
      count: div(byte_size(times), 8),
      metric: opts[:metric]
    }
  end

  defp search(plan, times, sinks, sources, opts, path) do
    widest =
      case Keyword.get(opts, :metric, :latency) do
        :latency -> false
        :widest -> true
      end

    Native.snapshots(
      plan.ref,
      times,
      nodes(plan, sinks),
      nodes(plan, sources),
      {widest, 1.0 * Keyword.get(opts, :processing_s, 0), path}
    )
  end

  defp nodes(plan, ids), do: Enum.map(ids, &Map.fetch!(plan.index, &1))

  @doc "Decode one zero-based epoch and source, returning nil for an unreachable sink set."
  def at(result, i, source) when is_integer(i) and i >= 0 and i < result.count do
    offset = 32 * (i * map_size(result.sources) + Map.fetch!(result.sources, source))
    decode(result.plan, binary_part(result.data, offset, 32), result.metric)
  end

  defp decode(
         plan,
         <<latency::float-native, width::float-native, via::32-native, hops::32-native,
           sink::32-native, link::32-native>>,
         metric
       ) do
    if latency >= 0 do
      %{
        latency_s: latency,
        bottleneck_bps: if(metric == :widest and hops > 0, do: width),
        next_hop: if(hops > 0, do: elem(plan.nodes, via)),
        link_id: if(hops > 0, do: elem(elem(plan.links, link), 0)),
        hops: hops,
        destination: elem(plan.nodes, sink)
      }
    end
  end

  @doc "Reconstruct one complete path at the source's own bottleneck threshold."
  def path(plan, t, source, sinks, opts \\ []) do
    opts = Keyword.validate!(opts, metric: :latency, processing_s: 0)
    {data, route} = search(plan, <<t::float-native>>, sinks, [source], opts, true)

    if row = decode(plan, data, opts[:metric]),
      do: Map.put(row, :link_ids, Enum.map(route, &elem(elem(plan.links, &1), 0)))
  end

  @doc "Book whole bundles sequentially by release time, decreasing priority, then id."
  def deliver(plan, flows, opts \\ []) do
    opts = Keyword.validate!(opts, processing_s: 0)
    ordered = Enum.sort_by(flows, &{&1.release_s, -Map.get(&1, :priority, 0), &1.id})
    indices(Enum.map(ordered, & &1.id))

    inputs =
      for f <- ordered,
          do:
            {Map.fetch!(plan.index, f.source), nodes(plan, f.destinations), f.release_s * 1.0,
             f.bits, Map.get(f, :bundle_bits, f.bits), f.deadline_s * 1.0}

    results = Native.deliver(plan.ref, inputs, opts[:processing_s] * 1.0)

    Enum.zip_with(ordered, results, fn f, rows ->
      bits = Enum.sum_by(rows, &elem(&1, 0))
      arrivals = Enum.map(rows, &elem(&1, 1))
      first = Enum.min(arrivals, fn -> nil end)
      last = Enum.max(arrivals, fn -> nil end)
      mean = if bits > 0, do: Enum.sum_by(rows, fn {b, t, _} -> b * (t - f.release_s) end) / bits
      bundles = for {b, t, hops} <- rows, do: %{bits: b, arrival_s: t, hops: evidence(plan, hops)}

      %{
        id: f.id,
        delivered_bits: bits,
        first_arrival_s: first,
        last_arrival_s: last,
        completion_latency_s: if(bits == f.bits, do: last - f.release_s),
        mean_latency_s: mean,
        bundles: bundles
      }
    end)
  end

  defp evidence(plan, hops) do
    for {i, d, s, e, t} <- hops do
      {id, a, b, _} = elem(plan.links, i)

      %{
        contact_id: id,
        from: if(d == 0, do: a, else: b),
        to: if(d == 0, do: b, else: a),
        start_s: s,
        end_s: e,
        arrival_s: t
      }
    end
  end

  @doc "Evaluate one declared spacecraft chain ending at a specific RF or optical downlink, without booking."
  def chain(plan, ids, ground, release, bits, processing \\ 0)
      when is_integer(bits) and bits > 0 and is_number(release) do
    known = Enum.all?(ids, &Map.has_key?(plan.index, &1))

    {code, hops} =
      if known do
        Native.chain(
          plan.ref,
          nodes(plan, ids),
          Map.get(plan.ids, ground, map_size(plan.ids)),
          1.0 * release,
          bits,
          1.0 * processing
        )
      else
        {1, []}
      end

    # A failed optical hop may still have unassigned service. Its latest
    # directional end is the only evidence the native chain could lack.
    code =
      if code == 1 and known do
        [a, b | _] = Enum.drop(ids, length(hops))
        t = if hops == [], do: release * 1.0, else: elem(List.last(hops), 4)
        missing = Native.unresolved(plan.ref, plan.index[a], plan.index[b], t)

        missing =
          if length(hops) + 2 == length(ids) do
            Enum.filter(missing, fn {i, _, _, _} -> i == plan.ids[ground] end)
          else
            missing
          end

        available =
          Enum.any?(missing, fn {i, d, s, e} ->
            {_, ends, _, _} = elem(elem(plan.resolvers, i).([{s, e}]), d)

            if ends != <<>> do
              <<last::float-native>> = binary_part(ends, byte_size(ends) - 8, 8)
              last > t
            end
          end)

        if available, do: 2, else: 1
      else
        code
      end

    %{
      status: elem({:delivered, :missing_service, :unassigned, :insufficient_capacity}, code),
      hops: evidence(plan, hops),
      delivered_bits: if(code == 0, do: bits, else: 0),
      latency_s: if(code == 0, do: elem(List.last(hops), 4) - release)
    }
  end
end
