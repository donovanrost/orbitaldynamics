defmodule Orbital.MissionAnalysis.Scheduling.SharedDemand do
  @moduledoc """
  Schedules fixed service windows against capped site demand measured in seconds.
  Windows on different assets may serve the same site simultaneously. Moving to a
  different site requires the declared slew and settling time. Each spacecraft
  optimizes its route against the remaining demand in deterministic asset order.
  Proposals for independent assets can be calculated concurrently. Up to twelve
  windows are optimized jointly. Larger fleets merge asset routes in asset-ID
  order. Long routes retain four alternatives per eligible frontier.
  """

  alias Orbital.Foundation.Arguments
  alias __MODULE__.{Native, Scalar}

  @doc false
  def schedule(
        opportunities,
        requests,
        %{
          sites: sites,
          site_change_s: transition,
          workers: workers
        },
        separation,
        evaluate
      )
      when is_map(sites) do
    request_map = request_map!(requests, sites)

    windows =
      for o <- opportunities,
          r = Map.fetch!(request_map, o["request_id"]),
          stop = o["starts_at_s"] + r.duration_s,
          stop <= o["ends_at_s"],
          do: %{
            "id" => o["id"],
            "asset" => o["asset_id"],
            "site" => r.subject.id,
            "start_s" => o["starts_at_s"],
            "end_s" => stop
          }

    proposed = plan!(windows, sites, transition, workers, separation)
    chosen = MapSet.new(proposed["selected"])
    {selected, skipped} = Enum.split_with(opportunities, &MapSet.member?(chosen, &1["id"]))

    with {:ok, activities, decisions, balances, attitude, report} <-
           evaluate_selected(selected, request_map, sites, evaluate) do
      {:ok, activities, decisions ++ Enum.map(skipped, &skipped_decision/1), balances, attitude,
       report}
    end
  end

  def schedule(_, _, _, _, _),
    do: raise(ArgumentError, "expected sites, site_change_s and workers for shared demand")

  @doc false
  def request_map!(requests, sites) do
    Enum.reduce(requests, %{}, fn
      %{subject: %{id: id}, model: model}, seen ->
        if Map.get(seen, id, model) != model,
          do: raise(ArgumentError, "independent models require distinct demand site IDs")

        Map.put(seen, id, model)

      _, seen ->
        seen
    end)

    Map.new(requests, fn request ->
      case request.subject do
        %{id: id} when is_map_key(sites, id) -> {request.id, request}
        _ -> raise ArgumentError, "shared demand requires a demand entry for every request site"
      end
    end)
  end

  @doc false
  def skipped_decision(o) do
    %{
      "asset_id" => o["asset_id"],
      "request_id" => o["request_id"],
      "opportunity_id" => o["id"],
      "reason" => "outside_shared_demand_route",
      "resource_ids" => []
    }
  end

  @doc false
  def evaluate_selected(selected, request_map, sites, evaluate) do
    evaluate_routes(fixed_starts(selected, request_map), request_map, sites, evaluate)
  end

  defp fixed_starts(selected, request_map) do
    selected
    |> Enum.sort_by(&{&1["asset_id"], &1["starts_at_s"], &1["id"]})
    |> Enum.map(fn o ->
      %{o | "ends_at_s" => o["starts_at_s"] + request_map[o["request_id"]].duration_s}
    end)
  end

  def evaluate_routes(fixed, request_map, sites, evaluate) do
    with {:ok, activities, decisions, balances, attitude} <- evaluate.(fixed, []) do
      {attitude, stats} =
        case attitude do
          {:sets, att, stats} -> {att, stats}
          att -> {att, nil}
        end

      actual =
        for a <- activities,
            do: %{
              "id" => a["opportunity_id"],
              "site" => request_map[a["request_id"]].subject.id,
              "start_s" => a["starts_at_s"],
              "end_s" => a["ends_at_s"]
            }

      {coverage, stats} = if stats, do: Map.pop(stats, "coverage"), else: {nil, nil}

      report = %{
        "strategy" => "shared_site_demand",
        "trials" => [],
        "status" => "asset_routes_evaluated",
        "demand" => summary(actual, sites, coverage),
        "proposed_count" => length(decisions)
      }

      report = if stats, do: Map.put(report, "site_search", stats), else: report

      {sessions, attitude} =
        if is_map(attitude), do: Map.pop(attitude, :route_sessions), else: {nil, attitude}

      report =
        if sessions do
          static =
            Enum.count(
              decisions,
              &(&1["reason"] in ["insufficient_resource_budget", "undeclared_resource_budget"])
            )

          screened = Enum.count(decisions, &screened?/1)

          Map.merge(report, %{
            "ledger_feedback" => true,
            "shortlisted_count" => length(decisions),
            "static_refusals" => static,
            "screen_refusals" => screened,
            "battery_upper_bound_refusals" =>
              Enum.count(decisions, fn decision ->
                Enum.any?(
                  get_in(decision, ["attitude_assessment", "attempts"]) || [],
                  &(get_in(&1, ["route_screen", "scope"]) == "resources")
                )
              end),
            "proposed_count" => Enum.count(decisions, &proposed?(&1, true)),
            "accepted_count" => length(activities)
          })
        else
          report
        end

      report = if sessions, do: Map.put(report, :route_sessions, sessions), else: report
      {:ok, activities, decisions, balances, attitude, report}
    end
  end

  @doc false
  def proposed?(decision, ledger?) do
    decision["reason"] != "outside_shared_demand_route" and
      (not ledger? or
         (decision["reason"] not in ["insufficient_resource_budget", "undeclared_resource_budget"] and
            not screened?(decision)))
  end

  defp screened?(decision) do
    case get_in(decision, ["attitude_assessment", "attempts"]) do
      [_ | _] = attempts ->
        Enum.all?(attempts, &(get_in(&1, ["route_screen", "scope"]) == "incoming"))

      _ ->
        false
    end
  end

  def plan!(windows, sites, transition_s, workers \\ 1, separation \\ 0) do
    {gaps, demand} = settings!(sites, transition_s, workers, separation)

    validate_windows!(windows, sites)

    if length(windows) <= 12 do
      path = Native.joint(windows, demand, sites, gaps, nil)
      summary(path, sites)
    else
      {path, _} = plan_assets(windows, sites, gaps, workers, demand, nil)
      summary(path, sites)
    end
  end

  # A capture satisfies its entire site in one visit. Use the requested
  # duration for credit, avoiding cancellation when subtracting large epochs.
  @doc false
  def capture_route(windows, sites, transition, workers, separation, balances) do
    {gaps, demand} = settings!(sites, transition, workers, separation)
    validate_windows!(windows, sites)
    eligible = Enum.filter(windows, &affordable?(balances[&1["asset"]], &1.costs))

    if length(eligible) <= 12 do
      sorted = Enum.sort_by(eligible, &{&1["start_s"], &1["id"]})
      {_, path} = Scalar.joint(sorted, demand, sites, gaps, %{}, {0, []}, balances)
      {path, 0}
    else
      alternatives = Enum.group_by(eligible, & &1["site"], & &1["asset"])
      capacity = {balances, Map.new(alternatives, fn {id, assets} -> {id, Enum.uniq(assets)} end)}
      plan_assets(eligible, sites, gaps, workers, demand, {:scalar, capacity})
    end
  end

  defp affordable?(balance, costs) do
    Enum.all?(costs, fn {key, cost} -> cost <= Map.get(balance, key, 0) end)
  end

  @doc false
  def reserve_costs(balance, costs) do
    if affordable?(balance, costs) do
      Enum.reduce(costs, balance, fn {key, cost}, acc -> Map.update(acc, key, 0, &(&1 - cost)) end)
    end
  end

  defp validate_windows!(windows, sites) do
    Enum.reduce(windows, MapSet.new(), fn w, seen ->
      # Opportunity IDs contain both the asset and request identifiers.
      id = w["id"]

      unless Orbital.Artifact.StableIdValidation.valid?(id),
        do: raise(ArgumentError, "invalid service window identifier")

      Arguments.id!(w["asset"])
      Arguments.number!(w["start_s"], "window start", -1.0e12, 1.0e12)
      Arguments.number!(w["end_s"], "window end", -1.0e12, 1.0e12)

      unless Map.has_key?(sites, w["site"]) and w["start_s"] < w["end_s"] and
               not MapSet.member?(seen, id),
             do: raise(ArgumentError, "invalid or duplicate service window #{id}")

      MapSet.put(seen, id)
    end)
  end

  defp settings!(sites, transition_s, workers, separation) do
    Arguments.number!(transition_s, "site change time", 0, 1.0e12)

    unless is_integer(workers) and workers in 1..64,
      do: raise(ArgumentError, "invalid worker count")

    Arguments.number!(separation, "asset separation", 0, 1.0e12)
    gaps = {separation, max(separation, transition_s)}

    demand =
      Map.new(sites, fn {id, site} ->
        Arguments.id!(id)
        Arguments.number!(site["priority"], "site priority", 0, 1.0e15)
        Arguments.number!(site["demand_s"], "site demand", 0, 1.0e12)
        {id, site["demand_s"]}
      end)

    {gaps, demand}
  end

  # Each group arrives in asset-ID order. Groups in a parallel wave have disjoint
  # site ledgers, so a serial scan makes the same decisions with one route resident.
  @doc false
  def select_groups(groups, eligible_count, sites, transition_s, workers, separation, reserve) do
    {gaps, demand} = settings!(sites, transition_s, workers, separation)

    groups = Stream.each(groups, &validate_windows!(&1, sites))

    if eligible_count <= 12 do
      path = Native.joint(Enum.concat(groups), demand, sites, gaps, nil)

      case reserve.(path) do
        {:error, _} = error -> error
        _ -> MapSet.new(path, & &1["id"])
      end
    else
      Enum.reduce_while(groups, {MapSet.new(), demand}, fn rows, {selected, remaining} ->
        {path, debited, _, _} = Native.route(rows, remaining, sites, gaps)

        case reserve.(path) do
          {:error, _} = error ->
            {:halt, error}

          _ ->
            {:cont,
             {Enum.reduce(path, selected, &MapSet.put(&2, &1["id"])),
              Map.merge(remaining, debited)}}
        end
      end)
      |> case do
        {:error, _} = error -> error
        {selected, _} -> selected
      end
    end
  end

  # Only committed activities consume shared demand. Keep the evaluator state
  # across groups so final replay still sees a single ordered fleet timeline.
  def fold_routes(store, scene, options, separation, requests, initial, evaluate) do
    alias Orbital.MissionAnalysis.{Budget, OpportunityPartitions}
    sites = options.sites
    {gaps, demand} = settings!(sites, options.site_change_s, options.workers, separation)

    OpportunityPartitions.ranges(store)
    |> Enum.reduce_while({initial, demand}, fn range, {state, remaining} ->
      work = fn ->
        {fixed, sessions} =
          Budget.time_stage("ledger_selection", fn ->
            rows = OpportunityPartitions.group(store, range)
            validate_windows!(rows, sites)
            {path, _, _, _} = Native.route(rows, remaining, sites, gaps)

            OpportunityPartitions.reserve(
              store,
              Enum.sum(for w <- path, do: :erlang.external_size(w["id"]))
            )

            ids = MapSet.new(path, & &1["id"])
            {selected, sessions} = OpportunityPartitions.load(store, ids, scene, range)
            {fixed_starts(selected, requests), sessions}
          end)

        with {:ok, next, accepted} <- evaluate.(fixed, sessions, state),
             {:ok, debits} <- accepted_debits(fixed, accepted, requests) do
          {:cont, {next, Native.commit(remaining, debits)}}
        else
          error -> {:halt, {error, remaining}}
        end
      end

      if store.frontier, do: OpportunityPartitions.Frontier.step(store.meter, work), else: work.()
    end)
    |> elem(0)
  end

  # Each current opportunity authorizes at most one debit. The evaluator
  # prepends activities, so preserve the returned order for fractional debits.
  defp accepted_debits(fixed, accepted, requests) do
    pending = Map.new(fixed, &{&1["id"], {&1["asset_id"], &1["request_id"]}})

    Enum.reduce_while(accepted, {pending, []}, fn a, {available, debits} ->
      id = Map.get(a, "opportunity_id", a["id"])
      asset = a["asset_id"]
      request = a["request_id"]

      case Map.pop(available, id) do
        {{^asset, ^request}, rest} ->
          site = requests[request].subject.id
          {:cont, {rest, [{site, a["ends_at_s"] - a["starts_at_s"]} | debits]}}

        _ ->
          {:halt, {:error, {:invalid_shared_demand_acceptance, id}}}
      end
    end)
    |> case do
      {:error, _} = error -> error
      {_, debits} -> {:ok, Enum.reverse(debits)}
    end
  end

  defp plan_assets(windows, sites, gaps, workers, demand, capacity) do
    # A site's daily demand couples even non-overlapping service windows.
    # Preserve spacecraft order at each site. Assets in the same wave have
    # disjoint ledgers, so proposals never require a second dynamic program.
    groups = windows |> Enum.group_by(& &1["asset"]) |> Enum.sort()

    {waves, _} =
      Enum.reduce(groups, {%{}, %{}}, fn {_asset, rows}, {waves, last} ->
        ids = rows |> Enum.map(& &1["site"]) |> Enum.uniq()
        wave = 1 + Enum.reduce(ids, 0, fn site, depth -> max(depth, Map.get(last, site, 0)) end)
        updated = Enum.reduce(ids, last, &Map.put(&2, &1, wave))
        {Map.update(waves, wave, [{rows, ids}], &[{rows, ids} | &1]), updated}
      end)

    {bookings, _remaining, trimmed} =
      waves
      |> Enum.sort()
      |> Enum.reduce({[], demand, 0}, fn {_wave, group}, {acc, remaining, trimmed} ->
        jobs =
          Enum.map(group, fn {rows, ids} ->
            {rows, Map.take(remaining, ids), Map.take(sites, ids)}
          end)

        plan = fn {rows, local, specs} ->
          case capacity do
            {:scalar, cap} ->
              path = Scalar.route(rows, local, specs, gaps)
              kept = Scalar.retain(path, sites, cap)
              {kept, Scalar.debit(local, kept), length(path) - length(kept), nil}

            nil ->
              Native.route(rows, local, specs, gaps)
          end
        end

        paths =
          if workers == 1 or length(jobs) == 1 do
            Enum.map(jobs, plan)
          else
            Task.async_stream(jobs, plan,
              ordered: true,
              max_concurrency: workers,
              timeout: :infinity
            )
            |> Enum.map(fn {:ok, path} -> path end)
          end

        Enum.reduce(paths, {acc, remaining, trimmed}, fn {kept, debited, removed, _},
                                                         {chosen, ledger, count} ->
          {Enum.reverse(kept, chosen), Map.merge(ledger, debited), count + removed}
        end)
      end)

    {Enum.reverse(bookings), trimmed}
  end

  def summary(bookings, sites), do: summary(bookings, sites, nil)

  defp summary(bookings, sites, coverage) do
    intervals =
      if Enum.any?(sites, fn {_, s} -> s["service"] != nil end),
        do:
          bookings
          |> Enum.sort_by(&{&1["site"], &1["start_s"]})
          |> Enum.reduce([], fn
            %{"site" => id, "start_s" => a, "end_s" => b},
            [%{"site" => id, "end_s" => e} = w | rest]
            when a <= e ->
              [%{w | "end_s" => max(e, b)} | rest]

            w, acc ->
              [w | acc]
          end),
        else: bookings

    delivered =
      Enum.reduce(intervals, Map.new(sites, fn {id, _} -> {id, 0} end), fn w, totals ->
        Map.update!(totals, w["site"], &(&1 + duration(w)))
      end)

    delivered =
      if coverage, do: Map.new(coverage, fn {id, m} -> {id, m["covered_s"]} end), else: delivered

    credited =
      Map.new(sites, fn {site, spec} ->
        {site, min(delivered[site], spec["demand_s"] || spec["service"]["seconds"])}
      end)

    ledger = %{
      "selected" => Enum.sort(Enum.map(bookings, & &1["id"])),
      "delivered_s" => delivered,
      "credited_s" => credited,
      "unmet_s" =>
        Map.new(sites, fn {id, spec} ->
          {id, (spec["demand_s"] || spec["service"]["seconds"]) - credited[id]}
        end),
      "weighted_score" => Enum.sum(for {id, spec} <- sites, do: spec["priority"] * credited[id])
    }

    if coverage,
      do:
        Map.merge(ledger, %{
          "coverage" => coverage,
          "met_count" => Enum.count(coverage, fn {_, m} -> m["met"] end)
        }),
      else: ledger
  end

  defp duration(%{credit: seconds}), do: seconds
  defp duration(w), do: w["end_s"] - w["start_s"]
end
