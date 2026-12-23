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
  @max_exact_labels 256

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
      sorted = Enum.sort_by(windows, &{&1["start_s"], &1["id"]})
      {_, path} = joint(sorted, demand, sites, gaps, %{}, {0, []}, nil)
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
      {_, path} = joint(sorted, demand, sites, gaps, %{}, {0, []}, balances)
      {path, 0}
    else
      alternatives = Enum.group_by(eligible, & &1["site"], & &1["asset"])
      capacity = {balances, Map.new(alternatives, fn {id, assets} -> {id, Enum.uniq(assets)} end)}
      plan_assets(eligible, sites, gaps, workers, demand, capacity)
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

  defp retain([], _, _), do: []
  defp retain(path, _, nil), do: path

  defp retain([first | _] = path, sites, {balances, alternatives}) do
    asset = first["asset"]
    budget = Map.fetch!(balances, asset)

    # Removing stops preserves separation. Between distinct sites at least
    # one original gap already covered the full site-change time.
    ranked =
      Enum.sort_by(path, fn w ->
        site = w["site"]

        {-duration(w) * sites[site]["priority"], Enum.count(alternatives[site], &(&1 > asset)),
         w["id"]}
      end)

    ranked
    |> fitting(budget)
    |> Enum.sort_by(& &1["start_s"])
    # Fractional debits can round differently in commitment order.
    |> fitting(budget)
  end

  defp fitting(rows, budget) do
    {kept, _} =
      Enum.reduce(rows, {[], budget}, fn w, {kept, left} = acc ->
        case reserve_costs(left, w.costs) do
          nil -> acc
          remaining -> {[w | kept], remaining}
        end
      end)

    Enum.reverse(kept)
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
      windows = groups |> Enum.concat() |> Enum.sort_by(&{&1["start_s"], &1["id"]})
      {_, path} = joint(windows, demand, sites, gaps, %{}, {0, []}, nil)
      reserve.(path)
      MapSet.new(path, & &1["id"])
    else
      {selected, _} =
        Enum.reduce(groups, {MapSet.new(), demand}, fn rows, {selected, remaining} ->
          path = route(rows, remaining, sites, gaps)
          reserve.(path)
          {Enum.reduce(path, selected, &MapSet.put(&2, &1["id"])), debit(remaining, path)}
        end)

      selected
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
            path = route(rows, remaining, sites, gaps)

            OpportunityPartitions.reserve(
              store,
              Enum.sum(for w <- path, do: :erlang.external_size(w["id"]))
            )

            ids = MapSet.new(path, & &1["id"])
            {selected, sessions} = OpportunityPartitions.load(store, ids, scene, range)
            {fixed_starts(selected, requests), sessions}
          end)

        case evaluate.(fixed, sessions, state) do
          {:ok, next, accepted} ->
            ledger =
              Enum.reduce(accepted, remaining, fn a, ledger ->
                id = requests[a["request_id"]].subject.id
                Map.update!(ledger, id, &max(0, &1 - (a["ends_at_s"] - a["starts_at_s"])))
              end)

            {:cont, {next, ledger}}

          error ->
            {:halt, {error, remaining}}
        end
      end

      if store.frontier, do: OpportunityPartitions.Frontier.step(store.meter, work), else: work.()
    end)
    |> elem(0)
  end

  # On small contested fixtures an earlier spacecraft may need to give up a
  # locally better slot to a spacecraft with no alternative.
  defp joint([], _, _, _, _, best, _), do: best

  defp joint(
         [w | rest],
         demand,
         sites,
         {same, change} = gaps,
         last,
         {score, path} = prefix,
         balances
       ) do
    skipped = joint(rest, demand, sites, gaps, last, prefix, balances)
    site = w["site"]
    asset = w["asset"]

    ready =
      case last[asset] do
        nil -> true
        {stop, prior} -> stop + if(prior == site, do: same, else: change) <= w["start_s"]
      end

    credit = min(demand[site], duration(w))
    remaining = if balances, do: reserve_costs(balances[asset], w.costs)

    if ready and
         (is_nil(balances) or
            (credit > 0 and sites[site]["priority"] > 0 and not is_nil(remaining))) do
      next = {score + credit * sites[site]["priority"], [w | path]}

      take =
        joint(
          rest,
          Map.update!(demand, site, &(&1 - credit)),
          sites,
          gaps,
          Map.put(last, asset, {w["end_s"], site}),
          next,
          if(balances, do: Map.put(balances, asset, remaining))
        )

      better(skipped, take)
    else
      skipped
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

        plan = fn {rows, local, specs} -> route(rows, local, specs, gaps) end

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

        Enum.reduce(paths, {acc, remaining, trimmed}, fn path, {chosen, ledger, count} ->
          kept = retain(path, sites, capacity)
          {Enum.reverse(kept, chosen), debit(ledger, kept), count + length(path) - length(kept)}
        end)
      end)

    {Enum.reverse(bookings), trimmed}
  end

  defp debit(ledger, path) do
    Enum.reduce(path, ledger, fn window, remaining ->
      Map.update!(remaining, window["site"], &max(0, &1 - duration(window)))
    end)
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

  # Labels ending at the same window need distinct histories only for sites whose
  # total available service exceeds the remaining cap and which occur repeatedly.
  defp route(rows, demand, sites, gaps) do
    rows =
      rows
      |> Enum.filter(&(demand[&1["site"]] > 0 and sites[&1["site"]]["priority"] > 0))
      |> Enum.sort_by(&{&1["end_s"], &1["id"]})

    limited =
      rows
      |> Enum.group_by(& &1["site"])
      |> Enum.filter(fn {id, ws} ->
        length(ws) > 1 and Enum.sum(Enum.map(ws, &duration/1)) > demand[id]
      end)
      |> MapSet.new(&elem(&1, 0))

    if length(rows) > 128 or MapSet.size(limited) > 8 do
      sweep_route(rows, demand, sites, gaps)
    else
      exact_route(rows, demand, sites, limited, gaps)
    end
  end

  defp exact_route(rows, demand, sites, limited, {same, transition}) do
    empty = {%{}, {0, []}}

    {_ends, {_score, reverse_path}} =
      Enum.reduce(rows, {[], {0, []}}, fn w, {ends, best} ->
        previous =
          for {last, labels} <- ends,
              last["end_s"] + if(last["site"] == w["site"], do: same, else: transition) <=
                w["start_s"],
              do: labels

        labels =
          Enum.reduce([[empty] | previous], %{}, fn previous_labels, acc ->
            Enum.reduce(previous_labels, acc, fn {usage, {score, path}}, frontier ->
              id = w["site"]
              used = Map.get(usage, id, 0)
              credit = min(duration(w), demand[id] - used)

              if credit > 0 do
                usage =
                  if MapSet.member?(limited, id),
                    do: Map.put(usage, id, used + credit),
                    else: usage

                next = {score + credit * sites[id]["priority"], [w | path]}

                if map_size(frontier) >= @max_exact_labels and not Map.has_key?(frontier, usage),
                  do: throw(:route_label_limit)

                Map.update(frontier, usage, next, &better(&1, next))
              else
                frontier
              end
            end)
          end)

        {[{w, labels} | ends], Enum.reduce(Map.values(labels), best, &better/2)}
      end)

    Enum.reverse(reverse_path)
  catch
    :route_label_limit -> sweep_route(rows, demand, sites, {same, transition})
  end

  # Activate completed paths at the earliest legal same-site and cross-site
  # starts. Large timelines retain the best four alternatives per frontier.
  # The score and ledger on every retained path are exact.
  defp sweep_route(rows, demand, sites, {same, change}) do
    events =
      Enum.flat_map(rows, fn w ->
        [
          {w["start_s"], 2, w["id"], w},
          {w["end_s"] + same, 0, w["id"], w},
          {w["end_s"] + change, 1, w["id"], w}
        ]
      end)
      |> Enum.sort()

    empty = {0, [], %{}}

    {_, _, _, {_, path, _}} =
      Enum.reduce(events, {%{}, %{}, [], empty}, fn {_, kind, id, w},
                                                    {pending, local, global, best} ->
        site = w["site"]

        case kind do
          2 ->
            labels =
              [empty | Map.get(local, site, []) ++ global]
              |> Enum.flat_map(fn {score, path, used} ->
                prior = Map.get(used, site, 0)
                credit = min(duration(w), demand[site] - prior)

                if credit > 0 do
                  [
                    {score + credit * sites[site]["priority"], [w | path],
                     Map.put(used, site, prior + credit)}
                  ]
                else
                  []
                end
              end)
              |> top_paths()

            candidate = List.first(labels, empty)

            {Map.put(pending, id, labels), local, global,
             if(elem(candidate, 0) > elem(best, 0), do: candidate, else: best)}

          0 ->
            labels = Map.fetch!(pending, id)
            {pending, Map.update(local, site, labels, &top_paths(&1 ++ labels)), global, best}

          1 ->
            {labels, pending} = Map.pop!(pending, id)
            {pending, local, top_paths(global ++ labels), best}
        end
      end)

    Enum.reverse(path)
  end

  defp top_paths(paths) do
    paths
    |> Enum.sort_by(&elem(&1, 0), :desc)
    |> Enum.uniq_by(fn {score, [w | _], _} -> {score, w["id"]} end)
    |> Enum.take(4)
  end

  defp better({a, _} = x, {b, _}) when a > b, do: x
  defp better({a, _}, {b, _} = y) when b > a, do: y

  defp better({_, xs} = x, {_, ys} = y) do
    if Enum.sort(Enum.map(xs, & &1["id"])) <= Enum.sort(Enum.map(ys, & &1["id"])), do: x, else: y
  end

  defp duration(%{credit: seconds}), do: seconds
  defp duration(w), do: w["end_s"] - w["start_s"]
end
