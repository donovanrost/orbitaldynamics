defmodule Orbital.MissionVerification.PlanValidation.SiteIrradiance do
  @moduledoc """
  Independent replay of site means from saved range, ground cosine and
  transmitted power. Geometry and power are evidence, not repropagated here.
  """

  alias Orbital.MissionVerification.PlanValidation.Relay

  @doc "Verify evidence and require every coverage request to meet its budgets."
  def strict(mission, report) do
    with :ok <- verify(mission, report) do
      if (mission["demand_distribution"]["rejected"] || []) == [] and
           Enum.all?(report["site_service"] || %{}, fn {_, s} ->
             is_nil(s["coverage"]) or s["met"]
           end), do: :ok, else: {:error, :coverage_unmet}
    end
  end

  def verify(mission, report) do
    requests = Enum.filter(mission["requests"], &(&1["model"] == "illumination"))
    locations = Map.new(mission["sites"] || [], &{&1["id"], &1})
    sites = Enum.group_by(requests, &(&1["site_id"] || &1["target"]["id"]))
    assets = Map.new(mission["assets"], &{&1["id"], &1})
    actual = report["site_service"] || %{}
    require!(Enum.sort(Map.keys(sites)) == Enum.sort(Map.keys(actual)), "site membership")

    ids = MapSet.new(mission["requests"], & &1["id"])
    activities = report["activities"]
    require!(Enum.all?(activities, &MapSet.member?(ids, &1["request_id"])), "unknown request")

    require!(
      length(Enum.uniq_by(activities, & &1["id"])) == length(activities),
      "duplicate activity"
    )

    ledger = report["scheduling_search"]["demand"]

    if ledger && requests != [] do
      require!(
        ledger["selected"] == Enum.sort(Enum.map(activities, & &1["opportunity_id"])),
        "committed membership"
      )
    end

    if Enum.any?(requests, &get_in(&1, ~w(parameters site_service coverage))) do
      require!(
        is_map(ledger["coverage"]) and map_size(ledger["coverage"]) == map_size(sites),
        "coverage membership"
      )

      Relay.motion!(report, activities)
    end

    grouped = Enum.group_by(activities, & &1["request_id"])

    for {id, rs} <- sites do
      targets = Enum.map(rs, &(&1["target"] || Map.fetch!(locations, id)))
      require!(is_binary(id) and length(Enum.uniq(targets)) == 1, "site coordinates")
      if ledger, do: require!(length(Enum.uniq_by(rs, & &1["duration_s"])) == 1, "cell duration")
      site = actual[id]
      specs = Map.new(rs, &{&1["id"], &1})
      rows = Enum.flat_map(rs, &Map.get(grouped, &1["id"], []))

      if c = site["coverage"] do
        require!(length(rs) == 1 and is_map(ledger), "coverage request")
        Relay.resolution!(mission, hd(rs), hd(targets), c)
      end

      check_site(site, rs, rows, assets, specs, ledger, id)
    end

    if ledger && ledger["coverage"] do
      require!(ledger["met_count"] == Enum.count(actual, fn {_, s} -> s["met"] end), "met count")
    end

    :ok
  rescue
    e in ArgumentError -> {:error, Exception.message(e)}
    _ -> {:error, "invalid site evidence"}
  end

  defp check_site(site, rs, rows, assets, specs, ledger, id) do
    declaration = Map.take(site, ~w(region target coverage))

    require!(
      Enum.all?(rs, &(&1["parameters"]["site_service"] == declaration)),
      "site declaration"
    )

    %{"kind" => "disk", "radius_km" => radius} = site["region"]
    %{"statistic" => "region_mean", "unit" => "W/m2", "value" => target} = site["target"]

    require!(
      is_number(target) and target > 0 and is_number(radius) and radius > 0,
      "invalid target"
    )

    coverage = site["coverage"]
    origin = Enum.min(Enum.map(rs, & &1["starts_at_s"]))

    for row <- rows do
      r = specs[row["request_id"]]
      t = row["starts_at_s"]
      d = r["duration_s"]

      require!(
        t >= r["starts_at_s"] and
          if(coverage, do: row["ends_at_s"] >= t + d, else: row["ends_at_s"] == t + d) and
          row["ends_at_s"] <= r["ends_at_s"],
        "activity interval"
      )

      if ledger && !coverage,
        do: require!(t == origin + round((t - origin) / d) * d, "cell alignment")
    end

    cuts =
      rows |> Enum.flat_map(&[&1["starts_at_s"], &1["ends_at_s"]]) |> Enum.uniq() |> Enum.sort()

    expected =
      for [a, b] <- Enum.chunk_every(cuts, 2, 1, :discard),
          members = Enum.filter(rows, &(&1["starts_at_s"] <= a and &1["ends_at_s"] >= b)),
          members != [],
          do: {a, b, members}

    require!(length(expected) == length(site["spans"]), "booked spans")

    totals =
      Enum.zip_with(expected, site["spans"], fn {a, b, members}, span ->
        ts = Enum.map(0..(ceil(b - a) - 1), &(a + &1)) ++ [b]
        require!(span["times_s"] == ts, "sample epochs")
        cs = span["contributors"]

        require!(
          length(cs) == length(members) and
            length(Enum.uniq_by(cs, & &1["asset_id"])) == length(cs),
          "member count"
        )

        contributions =
          for row <- members do
            c = Enum.find(cs, &(&1["activity_id"] == row["id"]))
            require!(is_map(c) and c["asset_id"] == row["asset_id"], "member identity")
            p = assets[row["asset_id"]]["payloads"]["illumination"]
            require!(c["payload"] == p, "payload evidence")

            require!(
              length(c["inputs"]) == length(ts) and length(c["values"]) == length(ts),
              "sample count"
            )

            Enum.zip_with(c["inputs"], c["values"], fn [range, cosine, power], v ->
              require!(
                range > 0 and cosine > 0 and cosine <= 1 and power >= 0 and
                  power <=
                    p["solar_irradiance_w_m2"] * p["mirror_area_m2"] * p["reflectivity"] *
                      p["atmospheric_transmission"] * (1 + 1.0e-12),
                "beam inputs"
              )

              r = range * :math.tan(p["solar_angular_diameter_deg"] * :math.pi() / 360)
              d = range * :math.tan((p["beam_pointing_bias_deg"] || 0) * :math.pi() / 180)

              {x, y} =
                if p["beam_pointing_bias_axis"] == "across_ground_azimuth",
                  do: {radius, radius * cosine},
                  else: {radius * cosine, radius}

              full = power * cosine / (:math.pi() * r * r * 1.0e6)
              value = full * fraction(x, y, r, d)
              tol = if d + max(x, y) <= r, do: 1.0e-12, else: 1.0e-8
              require!(abs(v - value) <= tol * full and v >= 0, "beam value")
              unless ledger, do: require!(v >= target, "singleton shortfall")
              {value, full, v}
            end)
          end

        require!(length(span["sums"]) == length(ts), "sum count")

        Enum.zip_with(Enum.zip(contributions), span["sums"], fn tuple, v ->
          parts = Tuple.to_list(tuple)
          tolerance = 1.0e-8 * Enum.sum_by(parts, &elem(&1, 1))
          sum = Enum.sum_by(parts, &elem(&1, 0))

          require!(
            abs(v - sum) <= tolerance and
              abs(v - Enum.sum_by(parts, &elem(&1, 2))) <= 1.0e-12 * max(v, 1.0e-15) and
              (not is_nil(coverage) or (v >= target and sum + tolerance >= target)),
            "summed shortfall or mismatch"
          )
        end)

        integral =
          Enum.sum(
            for [{t, u}, {z, v}] <- Enum.chunk_every(Enum.zip(ts, span["sums"]), 2, 1, :discard),
                do: (z - t) * (u + v) * 0.5
          )

        {b - a, integral, Enum.min(span["sums"]), length(cs)}
      end)

    {duration, _} =
      rs
      |> Enum.sort_by(& &1["starts_at_s"])
      |> Enum.reduce({0, origin}, fn r, {acc, last} ->
        {acc + max(0, r["ends_at_s"] - max(last, r["starts_at_s"])), max(last, r["ends_at_s"])}
      end)

    duration =
      if coverage, do: Enum.sum(for [a, b] <- coverage["intervals"], do: b - a), else: duration

    time = Enum.sum_by(totals, &elem(&1, 0))
    minimum = if time < duration, do: 0, else: Enum.min(Enum.map(totals, &elem(&1, 2)))
    mean = Enum.sum_by(totals, &elem(&1, 1)) / duration

    require!(
      abs(site["mean"] - mean) <= 1.0e-12 * max(mean, 1.0e-15) and site["minimum"] == minimum and
        site["max_contributors"] == Enum.max(Enum.map(totals, &elem(&1, 3)), fn -> 0 end),
      "site statistics"
    )

    time = if coverage, do: Relay.audit!(site, rows, ledger, id, target), else: time

    credit =
      if ledger && !coverage do
        %{"kind" => "time_at_target", "seconds" => cap} = site["service"]

        require!(is_number(cap) and cap >= 0, "service cap")

        require!(
          ledger["delivered_s"][id] == time and ledger["credited_s"][id] == min(time, cap) and
            ledger["unmet_s"][id] == max(0, cap - time),
          "ledger"
        )

        min(time, cap)
      else
        time
      end

    require!(site["time_at_target_s"] == time and site["credited_s"] == credit, "site credit")
  end

  defp require!(true, _), do: :ok
  defp require!(false, message), do: raise(ArgumentError, message)

  # Integrate perpendicular to the production slices. Chords now slide
  # relative to each other. A sine substitution resolves the end singularity.
  def fraction(a, b, r, d) do
    cond do
      d + max(a, b) <= r ->
        1.0

      d >= a + r ->
        0.0

      true ->
        h = min(b, r)

        f = fn theta ->
          y = h * :math.sin(theta)
          x = a * :math.sqrt(max(0, 1 - y * y / (b * b)))
          w = :math.sqrt(max(0, r * r - y * y))
          2 * max(0, min(x, d + w) - max(-x, d - w)) * h * :math.cos(theta) / (:math.pi() * a * b)
        end

        Enum.sum(
          for i <- 0..15 do
            u = :math.pi() * i / 32
            v = :math.pi() * (i + 1) / 32
            integrate(f, u, v, f.(u), f.((u + v) / 2), f.(v), 1.0e-12, 23)
          end
        )
    end
  end

  defp integrate(f, a, b, x, y, z, tol, depth) do
    mid = (a + b) / 2
    l = f.((a + mid) / 2)
    r = f.((mid + b) / 2)
    coarse = (b - a) * (x + 4 * y + z) / 6
    fine = (b - a) * (x + 4 * l + 2 * y + 4 * r + z) / 12

    if depth == 0 or abs(fine - coarse) < 15 * tol do
      fine + (fine - coarse) / 15
    else
      integrate(f, a, mid, x, l, y, tol / 2, depth - 1) +
        integrate(f, mid, b, y, r, z, tol / 2, depth - 1)
    end
  end
end
