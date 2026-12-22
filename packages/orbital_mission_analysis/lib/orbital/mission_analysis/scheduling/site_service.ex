defmodule Orbital.MissionAnalysis.Scheduling.SiteService do
  @moduledoc """
  Additive service on a site. Models supply contributions and reconstruction
  inputs. The scheduler and final replay share only the sampling convention.
  """
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Scheduling.Coverage

  def additive?(r),
    do: Code.ensure_loaded?(r.model) and function_exported?(r.model, :site_service, 1)

  def validate!(requests, shared) do
    active = Enum.filter(requests, &additive?/1)

    continuous = Enum.filter(active, & &1.model.site_service(&1)["coverage"])

    if continuous != [] do
      unless is_map(shared) and length(continuous) == length(requests) and
               length(Enum.uniq_by(continuous, & &1.subject.id)) == length(requests) and
               is_map(shared[:sites]) and map_size(shared.sites) == length(requests),
             do:
               raise(
                 ArgumentError,
                 "coverage requires global shared scheduling and one request per site"
               )

      for r <- continuous do
        duration = Coverage.validate!(r.model.site_service(r)["coverage"], r)

        unless shared.sites[r.subject.id]["service"] == %{
                 "kind" => "coverage",
                 "seconds" => duration
               },
               do: raise(ArgumentError, "coverage service must match resolved interval")
      end
    end

    if active != [] and is_map(shared) do
      if shared[:mode] == :bounded,
        do: raise(ArgumentError, "additive site service requires the global planner")

      if length(active) != length(requests),
        do: raise(ArgumentError, "shared scheduling requires one service policy")

      unless is_map(shared[:sites]) and shared[:workers] in 1..64,
        do: raise(ArgumentError, "expected shared sites and one to 64 workers")

      Enum.each(shared.sites, fn
        {_, %{"priority" => p, "service" => %{"kind" => "coverage"}} = spec}
        when continuous != [] and not is_map_key(spec, "demand_s") and is_number(p) and p >= 0 and
               p <= 1.0e15 ->
          :ok

        {_,
         %{"priority" => p, "service" => %{"kind" => "time_at_target", "seconds" => d} = service} =
             spec}
        when not is_map_key(spec, "demand_s") and map_size(service) == 2 and is_number(p) and
               p >= 0 and p <= 1.0e15 and is_number(d) and d >= 0 and d <= 1.0e12 ->
          :ok

        _ ->
          raise ArgumentError, "expected priority and time_at_target service seconds"
      end)

      unless is_number(shared[:site_change_s]) and shared.site_change_s >= 0 and
               shared.site_change_s <= 1.0e12,
             do: raise(ArgumentError, "invalid site change time")
    end

    for {_, rs} <- Enum.group_by(active, & &1.subject.id) do
      declarations =
        Enum.uniq_by(rs, fn r ->
          {r.model, r.subject, r.model.site_service(r), if(shared, do: r.duration_s)}
        end)

      if length(declarations) > 1, do: raise(ArgumentError, "inconsistent site service requests")
    end

    active != []
  end

  def times(a, b) do
    for(i <- 0..(ceil(b - a) - 1)//1, do: a + i) ++ [b]
  end

  # Unrefined studies only supply trajectory knots. Interpolate position by
  # cubic Hermite with the endpoint velocities, never extrapolating.
  def interpolate(asset, t) do
    {before, after_t} =
      Enum.split_while(asset.trajectory.states, &(Epoch.to_seconds(&1.epoch) < t))

    case after_t do
      [] ->
        {:error, :outside_trajectory}

      [right | _] ->
        cond do
          Epoch.to_seconds(right.epoch) == t -> {:ok, right}
          before == [] -> {:error, :outside_trajectory}
          true -> interpolate_between(List.last(before), right, t)
        end
    end
  end

  defp interpolate_between(left, right, t) do
    a = Epoch.to_seconds(left.epoch)
    h = Epoch.to_seconds(right.epoch) - a
    u = (t - a) / h

    pos =
      Vector3.add(
        Vector3.scale(left.position_km, (1 + 2 * u) * (1 - u) * (1 - u)),
        Vector3.scale(right.position_km, u * u * (3 - 2 * u))
      )

    pos = Vector3.add(pos, Vector3.scale(left.velocity_km_s, h * u * (1 - u) * (1 - u)))
    pos = Vector3.add(pos, Vector3.scale(right.velocity_km_s, h * u * u * (u - 1)))
    {:ok, %{left | epoch: Epoch.new!(t, left.epoch.scale), position_km: pos}}
  end

  def samples(r, asset, session, times, state_at) do
    times
    |> Enum.chunk_every(32)
    |> Enum.flat_map(fn ts ->
      states =
        Enum.map(ts, fn t ->
          Budget.charge!("endpoint")

          case state_at.(asset, t) do
            {:ok, state} -> state
            _ -> raise ArgumentError, "site service state unavailable"
          end
        end)

      case r.model.contributions(states, session) do
        {:ok, rows} when length(rows) == length(ts) -> rows
        _ -> raise ArgumentError, "site service evaluation failed"
      end
    end)
  end

  def meets?(r, asset, session, t, state_at) do
    if additive?(r) do
      target = r.model.site_service(r)["target"]["value"]

      Enum.all?(samples(r, asset, session, times(t, t + r.duration_s), state_at), fn {v, _} ->
        v >= target
      end)
    else
      true
    end
  end

  def verify_ledger!(sites, activities, ledger) do
    coverage = Map.filter(sites, fn {_, s} -> is_map(s["coverage"]) end)

    counts_match =
      if map_size(coverage) > 0 do
        is_map(ledger["coverage"]) and map_size(ledger["coverage"]) == map_size(coverage) and
          ledger["met_count"] == Enum.count(coverage, fn {_, s} -> s["met"] end)
      else
        is_nil(ledger["coverage"])
      end

    unless counts_match and
             Enum.sort(Enum.map(activities, & &1["opportunity_id"])) == ledger["selected"] and
             Enum.all?(sites, fn {id, site} ->
               site["time_at_target_s"] == ledger["delivered_s"][id] and
                 site["credited_s"] == ledger["credited_s"][id] and
                 (is_nil(site["coverage"]) or
                    (site["shortfall_s"] == ledger["unmet_s"][id] and
                       Map.take(site, Coverage.fields()) == ledger["coverage"][id]))
             end),
           do: raise(ArgumentError, "site service replay disagrees with committed demand")
  end

  def report(requests, activities, assets, sessions, shared, state_at) do
    by_asset = Map.new(assets, &{&1.id, &1})
    by_request = Map.new(requests, &{&1.id, &1})

    booked =
      activities
      |> Enum.filter(&additive?(by_request[&1["request_id"]]))
      |> Enum.group_by(&by_request[&1["request_id"]].subject.id)

    requests
    |> Enum.filter(&additive?/1)
    |> Enum.group_by(& &1.subject.id)
    |> Map.new(fn {id, rs} ->
      request = hd(rs)
      declaration = request.model.site_service(request)
      target = declaration["target"]["value"]

      windows =
        rs
        |> Enum.map(&{&1.starts_at_s, &1.ends_at_s})
        |> Enum.sort()
        |> Enum.reduce([], fn
          {a, b}, [{x, y} | rest] when a <= y -> [{x, max(y, b)} | rest]
          interval, all -> [interval | all]
        end)

      coverage = declaration["coverage"]

      duration =
        if coverage,
          do: Coverage.validate!(coverage, request),
          else: Enum.sum(for {a, b} <- windows, do: b - a)

      rows = Map.get(booked, id, [])

      cuts =
        rows |> Enum.flat_map(&[&1["starts_at_s"], &1["ends_at_s"]]) |> Enum.uniq() |> Enum.sort()

      spans =
        for [a, b] <- Enum.chunk_every(cuts, 2, 1, :discard),
            members = Enum.filter(rows, &(&1["starts_at_s"] <= a and &1["ends_at_s"] >= b)),
            members != [] do
          ts = times(a, b)

          contributors =
            for row <- Enum.sort_by(members, & &1["asset_id"]) do
              asset = by_asset[row["asset_id"]]
              r = by_request[row["request_id"]]
              session = Map.fetch!(sessions, {asset.id, r.id})
              values = samples(r, asset, session, ts, state_at)

              %{
                "activity_id" => row["id"],
                "asset_id" => asset.id,
                "payload" => asset.capabilities[r.model],
                "values" => Enum.map(values, &elem(&1, 0)),
                "inputs" => Enum.map(values, &elem(&1, 1))
              }
            end

          sums = Enum.zip_with(Enum.map(contributors, & &1["values"]), &Enum.sum/1)

          if (is_nil(coverage) and Enum.min(sums) < target) or
               (is_nil(shared) and Enum.any?(contributors, &(Enum.min(&1["values"]) < target))),
             do: raise(ArgumentError, "site service shortfall at #{id}")

          %{"times_s" => ts, "sums" => sums, "contributors" => contributors}
        end

      elapsed = Enum.sum(for s <- spans, do: List.last(s["times_s"]) - hd(s["times_s"]))

      integral =
        Enum.sum(
          for s <- spans,
              [{a, x}, {b, y}] <-
                Enum.chunk_every(Enum.zip(s["times_s"], s["sums"]), 2, 1, :discard),
              do: (b - a) * (x + y) / 2
        )

      service =
        if shared, do: shared.sites[id]["service"], else: %{"kind" => "independent_requests"}

      result =
        Map.merge(declaration, %{
          "service" => service,
          "spans" => spans,
          "time_at_target_s" => elapsed,
          "credited_s" => min(elapsed, service["seconds"] || elapsed),
          "mean" => integral / duration,
          "minimum" =>
            if(elapsed < duration, do: 0.0, else: Enum.min(Enum.flat_map(spans, & &1["sums"]))),
          "max_contributors" =>
            Enum.max(Enum.map(spans, &length(&1["contributors"])), fn -> 0 end)
        })

      if coverage do
        for row <- rows do
          a = row["starts_at_s"]
          b = row["ends_at_s"]

          unless b - a >= request.duration_s and
                   Enum.any?(coverage["intervals"], fn [l, u] ->
                     a >= l and b <= u and a - l == round(a - l) and
                       (b == u or b - l == round(b - l))
                   end),
                 do: raise(ArgumentError, "invalid coverage booking")
        end

        {id, Map.merge(result, Coverage.measure(coverage, Coverage.from_spans(spans), target))}
      else
        {id, result}
      end
    end)
  end
end
