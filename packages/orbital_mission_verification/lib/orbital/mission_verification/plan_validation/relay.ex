defmodule Orbital.MissionVerification.PlanValidation.Relay do
  @moduledoc "Coverage audit from saved Sun brackets, independently checked beam samples and activity boundaries."
  alias Orbital.Foundation.{CentralBody, Ellipsoid, Vector3}
  @rad :math.pi() / 180

  def resolution!(mission, q, site, c) do
    p = q["parameters"]
    body = CentralBody.earth()

    {up, r} =
      Ellipsoid.site(
        CentralBody.surface(body),
        site["latitude_deg"],
        site["longitude_deg"],
        site["altitude_km"]
      )

    g = Vector3.norm(r)
    tilt = :math.atan2(Vector3.norm(Vector3.cross(r, up)), Vector3.dot(r, up)) / @rad
    shell = mission["demand_distribution"]["shell_radius_km"]
    e = max(site["minimum_elevation_deg"], p["minimum_elevation_deg"])
    eta = (90 - e + tilt) * @rad

    limit =
      (:math.acos(body.equatorial_radius_km / shell) + eta -
         :math.asin(g / shell * :math.sin(eta))) / @rad + tilt

    check(
      shell == c["shell_radius_km"] and c["shadow_radius_km"] == body.equatorial_radius_km and
        c["minimum_elevation_deg"] == e and abs(c["tilt_deg"] - tilt) < 1.0e-9 and
        abs(c["site_radius_km"] - g) < 1.0e-8 and abs(c["depression_limit_deg"] - limit) < 1.0e-9
    )

    first = mission["epoch_s"]
    last = first + mission["duration_s"]

    ranges =
      case c["rule"] do
        %{"kind" => "union", "windows" => windows} ->
          check(length(windows) >= 2 and length(windows) == length(c["windows"]))

          pairs =
            Enum.zip_with(windows, c["windows"], fn rule, row ->
              check(rule["kind"] == "solar")
              window!(rule, row, up, first, last)
            end)

          union = union(pairs)
          check(union == c["requested"])
          union

        rule ->
          [window!(rule, c, up, first, last)]
      end

    spans = c["intervals"]
    check(hd(hd(spans)) == q["starts_at_s"] and List.last(List.last(spans)) == q["ends_at_s"])

    parts =
      Enum.sort(
        for([a, b] <- spans, do: {a, b, "lit"}) ++
          for(z <- c["truncated"], do: {z["from"], z["to"], z["reason"]})
      )

    {expected, remaining} =
      Enum.map_reduce(ranges, parts, fn [x, y], rest ->
        {group, rest} = Enum.split_while(rest, fn {a, _, _} -> a < y end)
        {partition!(group, x, y, first, last), rest}
      end)

    check(remaining == [])

    actual =
      for edge <- c["edges"] do
        reason = edge["reason"]
        h = if reason == "site_not_dark", do: p["maximum_target_sun_elevation_deg"], else: -limit
        bracket!(edge, up, h, reason, first, last)
        {edge["time_s"], reason, edge["event"]}
      end

    check(Enum.sort(actual) == List.flatten(expected))
  end

  defp window!(rule, row, up, first, last) do
    [x, y] = row["requested"]
    check(is_number(x) and is_number(y) and x < y)

    case rule["kind"] do
      "absolute" ->
        check(row["anchor"] == :null and [x, y] == [rule["starts_at_s"], rule["ends_at_s"]])

      "solar" ->
        edge = row["anchor"]
        h = rule["sun_elevation_deg"]
        check(is_number(h) and h >= -18 and h <= 0)
        bracket!(edge, up, h, "anchor", first, last)

        check(
          rule["event"] == edge["event"] and x == edge["time_s"] + rule["offset_s"] and
            y == x + rule["duration_s"]
        )
    end

    [x, y]
  end

  # Sweep endpoint counts independently of the resolver's interval merge.
  defp union(pairs) do
    events =
      Enum.flat_map(pairs, fn [a, b] -> [{a, 1}, {b, -1}] end)
      |> Enum.sort_by(fn {t, d} -> {t, -d} end)

    {_, _, ranges} =
      Enum.reduce(events, {0, nil, []}, fn
        {a, 1}, {0, _, acc} -> {1, a, acc}
        {b, -1}, {1, a, acc} -> {0, nil, [[a, b] | acc]}
        {_, d}, {n, a, acc} -> {n + d, a, acc}
      end)

    Enum.reverse(ranges)
  end

  defp partition!(parts, x, y, first, last) do
    check(
      y ==
        Enum.reduce(parts, x, fn {a, b, reason}, cursor ->
          check(a == cursor and b > a)

          case reason do
            "outside_horizon" ->
              check(b <= first or a >= last)

            kind when kind in ["lit", "site_not_dark", "reflector_shadow"] ->
              check(a >= first and b <= last)
          end

          b
        end)
    )

    for [{_, t, l}, {_, _, r}] <- Enum.chunk_every(parts, 2, 1, :discard),
        t > first and t < last do
      check(l == "lit" != (r == "lit"))
      reason = if l == "lit", do: r, else: l
      direction = if l == "lit" == (reason == "site_not_dark"), do: "dawn", else: "dusk"
      {t, reason, direction}
    end
  end

  defp bracket!(edge, up, h, reason, first, last) do
    [[a, s], [b, t]] = edge["bracket"]
    check(a >= first and b <= last and b > a and b - a <= 0.0005 and edge["reason"] == reason)

    [u, v] =
      for sun <- [s, t] do
        vector = List.to_tuple(sun)
        check(abs(Vector3.norm(vector) - 1) < 1.0e-10)
        Vector3.dot(vector, up)
      end

    z = :math.sin(h * @rad)
    descending = u > z and v <= z
    ascending = u <= z and v > z
    check((descending or ascending) and abs(u - v) < 1.0e-6)
    check(edge["event"] == if(u < v, do: "dawn", else: "dusk"))
    check(edge["time_s"] == if(ascending != (reason == "reflector_shadow"), do: a, else: b))
  end

  def motion!(report, rows) do
    if is_map(report["attitude_planning"]) or Enum.any?(rows, &is_list(&1["attitude_profile"])) do
      plans = Enum.group_by(report["attitude_planning"]["transitions"], & &1["to_activity_id"])

      check(map_size(plans) == length(rows))

      for {_, timeline} <- Enum.group_by(rows, & &1["asset_id"]) do
        Enum.reduce(Enum.sort_by(timeline, & &1["starts_at_s"]), nil, fn a, previous ->
          [p] = Map.fetch!(plans, a["id"])

          if previous do
            check(
              p["from_activity_id"] == previous["id"] and
                p["source_epoch_s"] == previous["ends_at_s"]
            )
          else
            check(p["from_activity_id"] == :null)
          end

          gap = a["starts_at_s"] - p["source_epoch_s"]

          check(
            p["asset_id"] == a["asset_id"] and p["destination_epoch_s"] == a["starts_at_s"] and
              is_number(p["required_s"]) and p["required_s"] >= 0 and p["required_s"] <= gap and
              p["available_s"] == gap and
              hd(a["attitude_profile"])["epoch_s"] == a["starts_at_s"]
          )

          elapsed =
            Enum.reduce(p["phases"], 0, fn phase, last ->
              check(
                abs(phase["starts_after_s"] - last) < 1.0e-6 and
                  phase["ends_after_s"] >= phase["starts_after_s"]
              )

              phase["ends_after_s"]
            end)

          check(abs(elapsed - gap) < 1.0e-6)
          a
        end)
      end
    end
  end

  def audit!(site, rows, ledger, id, target) do
    c = site["coverage"]
    ends = Map.new(rows, &{&1["id"], &1["ends_at_s"]})

    for row <- rows do
      a = row["starts_at_s"]
      b = row["ends_at_s"]

      check(
        Enum.any?(c["intervals"], fn [l, r] ->
          a >= l and b <= r and a == l + round(a - l) and (b == r or b == l + round(b - l))
        end)
      )
    end

    samples =
      Map.new(
        for span <- site["spans"],
            pairs =
              Enum.map(span["contributors"], fn beam ->
                Enum.map(beam["values"], &{ends[beam["activity_id"]], &1})
              end),
            [{t, x, vs}, {_, y, ws}] <-
              Enum.chunk_every(
                Enum.zip([span["times_s"], span["sums"], Enum.zip(pairs)]),
                2,
                1,
                :discard
              ) do
          {t * 1.0, {min(x, y), Enum.zip(Tuple.to_list(vs), Tuple.to_list(ws)), x, y}}
        end
      )

    lit = Map.filter(samples, fn {_, {v, _, _, _}} -> v >= target end)
    departures = MapSet.new(Map.values(ends), &(&1 * 1.0))

    gaps =
      for [a, b] <- c["intervals"],
          group <- Enum.chunk_by(0..(ceil(b - a) - 1), &Map.has_key?(lit, 1.0 * a + &1)),
          l = a + hd(group),
          not Map.has_key?(lit, 1.0 * l) do
        r = min(b, a + List.last(group) + 1)

        kind =
          cond do
            l == a -> "start"
            r == b -> "end"
            MapSet.member?(departures, 1.0 * l) -> "handover"
            true -> "interior"
          end

        %{"from" => l, "to" => r, "length_s" => r - l, "kind" => kind}
      end

    v = c["handover_overlap_s"]
    check(is_integer(v) and v in 0..86400)

    handovers =
      for e <- Enum.sort(departures), Map.has_key?(lit, e) and Map.has_key?(lit, e - 1) do
        ok =
          Enum.all?(1..v//1, fn i ->
            case samples[e - i] do
              nil ->
                false

              {_, pairs, _, _} ->
                active = Enum.filter(pairs, fn {{stop, _}, _} -> stop > e end)

                Enum.sum_by(active, fn {{_, x}, _} -> x end) >= target and
                  Enum.sum_by(active, fn {_, {_, y}} -> y end) >= target
            end
          end)

        %{"at_s" => e, "overlap_met" => ok}
      end

    spare =
      Enum.sum(
        for [l, r] <- c["intervals"],
            {t, {_, pairs, x, y}} <- lit,
            t >= l and t < r,
            {{_, u}, {_, w}} <- pairs,
            min(x - u, y - w) >= target,
            do: min(1, r - t)
      )

    low = Enum.min(for({_, {z, _, _, _}} <- lit, do: z), fn -> nil end)
    longest = Enum.max(Enum.map(gaps, & &1["length_s"]), fn -> 0 end)
    missing = Enum.sum_by(gaps, & &1["length_s"])
    duration = Enum.sum(for [a, b] <- c["intervals"], do: b - a)
    covered = duration - missing
    requested = if c["rule"]["kind"] == "union", do: c["requested"], else: [c["requested"]]
    requested_s = Enum.sum(for [x, y] <- requested, do: y - x)
    g = c["max_gap_s"]

    check(
      (g == :null or (is_number(g) and g >= 0)) and is_number(c["max_shortfall_s"]) and
        c["max_shortfall_s"] >= 0
    )

    met =
      (g == :null or longest <= g) and missing <= c["max_shortfall_s"] and
        Enum.all?(handovers, & &1["overlap_met"])

    check(
      site["service"] == %{"kind" => "coverage", "seconds" => duration} and site["met"] == met and
        site["gaps"] == gaps and
        site["handovers"] == handovers and site["longest_gap_s"] == longest and
        site["shortfall_s"] == missing and site["effective_s"] == duration and
        site["covered_s"] == covered and site["coverage_fraction"] == covered / duration and
        site["requested_fraction"] == covered / requested_s and
        site["surplus_beam_s"] == spare and
        site["min_margin"] == if(low, do: low - target, else: :null) and
        site["min_ratio"] == if(low, do: low / target, else: :null)
    )

    check(
      ledger["delivered_s"][id] == covered and ledger["credited_s"][id] == covered and
        ledger["unmet_s"][id] == missing
    )

    fields =
      ~w(gaps handovers met longest_gap_s shortfall_s effective_s covered_s coverage_fraction requested_fraction surplus_beam_s min_margin min_ratio credited_s time_at_target_s)

    check(ledger["coverage"][id] == Map.take(site, fields))
    covered
  end

  defp check(true), do: :ok
  defp check(_), do: raise(ArgumentError, "inconsistent coverage evidence")
end
