defmodule Orbital.MissionAnalysis.Scheduling.VerifiedRoute do
  @moduledoc false

  # A label carries the debits of one feasible prefix. Activating it at the
  # same-site and cross-site release times keeps the search linear in the
  # number of slots for a fixed frontier width, apart from the event sort.
  @width 8

  def slots(opportunities, requests, sites, step, max_starts) do
    Enum.reduce(opportunities, {[], 0}, fn o, {slots, truncated} ->
      r = Map.fetch!(requests, o["request_id"])
      site = r.subject.id
      spec = Map.fetch!(sites, site)
      first = o["starts_at_s"]
      last = o["ends_at_s"] - r.duration_s

      if last < first or spec["priority"] == 0 or spec["demand_s"] == 0 do
        {slots, truncated}
      else
        n = floor((last - first) / step)
        count = min(n + 1, min(3, max_starts))
        starts = for i <- 0..(count - 1), do: first + div(i * n, max(1, count - 1)) * step

        rows =
          for t <- starts, t + r.duration_s <= o["ends_at_s"] do
            %{
              id: o["id"],
              site: site,
              request: r,
              opportunity: o,
              start: t,
              stop: t + r.duration_s
            }
          end

        {rows ++ slots, truncated + max(0, n + 1 - count)}
      end
    end)
  end

  def select(slots, sites, budget, same, change, excluded, feasible, finish \\ fn _ -> true end) do
    events =
      for s <- slots,
          not MapSet.member?(excluded, key(s)),
          event <- [
            {s.start, 2},
            {s.stop + same, 0},
            {s.stop + max(same, change), 1}
          ],
          do: {event, s.id, s.start, s}

    empty = %{score: 0, path: [], tie: [], ids: MapSet.new(), used: %{}, budget: budget}
    initial = {%{}, %{}, [], empty, 0}

    {_, _, _, best, budget_pruned} =
      Enum.reduce(Enum.sort(events), initial, fn {{_, kind}, id, t, s},
                                                 {pending, local, global, best, pruned} ->
        k = {id, t}

        case kind do
          2 ->
            {proposals, pruned} =
              Enum.reduce([empty | Map.get(local, s.site, []) ++ global], {[], pruned}, fn label,
                                                                                           {labels,
                                                                                            count} ->
                spec = sites[s.site]
                used = Map.get(label.used, s.site, 0)
                credit = min(s.stop - s.start, spec["demand_s"] - used)

                cond do
                  credit <= 0 or MapSet.member?(label.ids, s.id) ->
                    {labels, count}

                  Enum.any?(s.request.resource_costs, fn {k, v} ->
                    v > Map.get(label.budget, k, 0)
                  end) ->
                    {labels, count + 1}

                  not feasible.(List.first(label.path), s) ->
                    {labels, count}

                  true ->
                    remaining =
                      Enum.reduce(s.request.resource_costs, label.budget, fn {k, v}, b ->
                        Map.update(b, k, 0, &(&1 - v))
                      end)

                    next = %{
                      score: label.score + credit * spec["priority"],
                      used: Map.put(label.used, s.site, used + credit),
                      path: [s | label.path],
                      tie: Enum.sort([key(s) | label.tie]),
                      ids: MapSet.put(label.ids, s.id),
                      budget: remaining
                    }

                    {[next | labels], count}
                end
              end)

            top = frontier(proposals)
            best = if finish.(s), do: hd(frontier([best | top])), else: best
            {Map.put(pending, k, top), local, global, best, pruned}

          0 ->
            paths = Map.fetch!(pending, k)

            {pending, Map.update(local, s.site, paths, &frontier(&1 ++ paths)), global, best,
             pruned}

          1 ->
            {paths, pending} = Map.pop!(pending, k)
            {pending, local, frontier(global ++ paths), best, pruned}
        end
      end)

    {Enum.reverse(best.path), budget_pruned}
  end

  defp frontier(labels) do
    labels
    |> Enum.sort_by(fn p -> {-p.score, p.tie} end)
    |> Enum.uniq_by(& &1.tie)
    |> Enum.take(@width)
  end

  defp key(s), do: {s.id, s.start}

  def run(asset, opportunities, runtime, options, separation, screen, replay, endpoints) do
    rounds = Map.get(options, :max_rounds, 8)
    origin = runtime.policy.horizon.start.seconds_since_j2000

    unless is_integer(rounds) and rounds in 1..64,
      do: raise(ArgumentError, "expected 1..64 replay rounds")

    {slots, truncated} =
      slots(
        opportunities,
        runtime.requests,
        options.sites,
        runtime.policy.search_step_s,
        runtime.policy.max_candidate_starts
      )

    {screen_us, {slots, feasible, finish}} = :timer.tc(fn -> screen.(slots) end)

    choose = fn excluded, singleton ->
      select(
        slots,
        options.sites,
        asset.resource_budgets,
        separation,
        options.site_change_s,
        excluded,
        fn prev, slot ->
          (not singleton or prev == nil) and feasible.(prev, slot) and
            not MapSet.member?(excluded, {if(prev, do: key(prev)), key(slot)})
        end,
        finish
      )
    end

    validate = fn path ->
      bookings =
        Enum.map(path, fn s ->
          %{
            "asset_id" => asset.id,
            "request_id" => s.request.id,
            "starts_at_s" => s.start,
            "ends_at_s" => s.stop,
            "opportunity" => s.opportunity
          }
        end)

      with {:ok, activities, decisions, balances, attitude} <- replay.(bookings) do
        if attitude["planning_status"] == "supported" or path == [] do
          case endpoints.(activities) do
            {:ok, verified} ->
              {:ok, verified, decisions, balances, attitude}

            {:invalid,
             {:activity_endpoint_verification_failed, {:scheduled_endpoint_ineligible, id}}} ->
              {:error,
               {:booking_rejected, String.replace_prefix(id, "activity:", ""),
                %{"scope" => "activity", "reason" => "endpoint_ineligible"}}}

            error ->
              error
          end
        else
          resources =
            case attitude["resource_feasibility"] do
              %{"assets" => by_asset} -> by_asset[asset.id]
              _ -> nil
            end

          {booking, failure} = resource_failure(resources, path, attitude)
          {:error, {:booking_rejected, booking.id, failure}}
        end
      end
    end

    initial = %{
      failures: [],
      pruned: 0,
      origin: origin,
      stop: runtime.policy.horizon.stop.seconds_since_j2000,
      rounds: 0,
      retained_path: [],
      proposed: 0,
      select_us: 0,
      replay_us: 0,
      memo: Map.get(options, :route_proofs, %{}),
      avoided: 0,
      replayed: 0
    }

    with {:ok, activities, decisions, balances, attitude, stats} <-
           repair(rounds, MapSet.new(), choose, validate, initial) do
      actual =
        for a <- activities,
            do: %{
              "id" => a["opportunity_id"],
              "site" => runtime.requests[a["request_id"]].subject.id,
              "start_s" => a["starts_at_s"],
              "end_s" => a["ends_at_s"]
            }

      {:ok, activities, decisions, balances, attitude,
       %{
         "strategy" => "shared_site_demand",
         "demand" =>
           Orbital.MissionAnalysis.Scheduling.SharedDemand.summary(actual, options.sites),
         "status" => attitude["planning_status"],
         "trials" => [],
         "repair_failures" => Enum.reverse(stats.failures),
         "rounds" => stats.rounds,
         "truncated_starts" => truncated,
         "static_budget_pruned_labels" => stats.pruned,
         "unresolved" =>
           if(stats.rounds == rounds and activities == [],
             do: Enum.filter(stats.failures, &(&1["round"] == rounds)),
             else: []
           ),
         "idle_status" => if(activities == [], do: attitude["planning_status"], else: :null),
         "timings_ms" => %{
           "arc_screen" => screen_us / 1000,
           "route_selection" => stats.select_us / 1000,
           "verification" => stats.replay_us / 1000
         },
         :route_proofs => stats.memo,
         "verification_reused" => stats.avoided,
         "verification_performed" => stats.replayed,
         "proposed_count" => stats.proposed
       }}
    end
  catch
    {:route_pointing_failed, why} -> {:error, {:route_pointing_failed, why}}
  end

  defp resource_failure(%{"models" => models, "status" => status}, path, _)
       when status != "supported" do
    models = Orbital.MissionAnalysis.ReportData.encode(models)
    model = Enum.find(models, &(&1["status"] != "supported"))

    issue =
      Enum.find_value(model["levels"] || [], fn l ->
        if is_map(l["first_issue"]), do: l["first_issue"]
      end)

    epoch = if issue, do: issue["ends_at_s"], else: List.last(path).stop
    booking = Enum.filter(path, &(&1.start <= epoch)) |> List.last() || hd(path)
    {booking, %{"scope" => "resources", "reason" => model["id"], "status" => status}}
  end

  defp resource_failure(_, path, attitude),
    do:
      {List.last(path),
       %{
         "scope" => "terminal",
         "reason" => "horizon_check",
         "status" => attitude["planning_status"]
       }}

  defp repair(remaining, excluded, choose, validate, stats) do
    {us, {path, pruned}} =
      :timer.tc(fn ->
        cond do
          remaining == 0 -> {[], 0}
          stats.retained_path != [] -> {stats.retained_path, 0}
          true -> choose.(excluded, remaining == 1 and stats.rounds > 0)
        end
      end)

    stats = %{
      stats
      | rounds: stats.rounds + if(path == [], do: 0, else: 1),
        pruned: stats.pruned + pruned,
        select_us: stats.select_us + us,
        proposed: stats.proposed + length(path)
    }

    signature = Enum.map(path, &key/1)

    {result, stats} =
      case Map.fetch(stats.memo, signature) do
        {:ok, proof} ->
          {proof, %{stats | avoided: stats.avoided + 1}}

        :error ->
          {us, result} = :timer.tc(fn -> validate.(path) end)

          {result,
           %{
             stats
             | replay_us: stats.replay_us + us,
               replayed: stats.replayed + 1,
               memo: Map.put(stats.memo, signature, compact_proof(result))
           }}
      end

    case result do
      {:ok, a, d, b, r} ->
        {:ok, a, d, b, r, stats}

      {:error, {:booking_rejected, id, failure}} when path != [] ->
        retry([{id, failure}], path, remaining, excluded, choose, validate, stats)

      {:error, {:bookings_rejected, failures}} when path != [] ->
        retry(failures, path, remaining, excluded, choose, validate, stats)

      error ->
        error
    end
  end

  # The caller binds this cache to one immutable discovery job. A proof may
  # only be reused after selection reproduces every opportunity and epoch.
  defp compact_proof({:ok, activities, _, balances, att}) do
    activities =
      Enum.map(
        activities,
        &Map.take(
          &1,
          ~w(id opportunity_id request_id asset_id starts_at_s ends_at_s endpoint_evaluation_count)
        )
      )

    resource =
      case att["resource_feasibility"] do
        %{"assets" => assets} = r ->
          rows =
            Map.new(assets, fn {id, row} ->
              models = Orbital.MissionAnalysis.ReportData.encode(row["models"] || [])

              {id,
               %{
                 "status" => row["status"],
                 "models" =>
                   Enum.map(
                     models,
                     &Map.take(&1, ~w(id status state_comparison resolution_status))
                   )
               }}
            end)

          Map.put(Map.take(r, ~w(status model_evaluation_count)), "assets", rows)

        other ->
          other
      end

    att =
      att
      |> Map.take(~w(planning_status path_status model_evaluation_count path_constraints))
      |> Map.put("resource_feasibility", resource)

    att =
      if is_map(att["path_constraints"]),
        do: Map.update!(att, "path_constraints", &Map.take(&1, ~w(rule_evaluation_count))),
        else: att

    {:ok, activities, [], balances, att}
  end

  defp compact_proof(result), do: result

  defp retry(failures, path, remaining, excluded, choose, validate, stats) do
    {excluded, history} =
      Enum.reduce(failures, {excluded, stats.failures}, fn {id, failure}, {excluded, history} ->
        i = Enum.find_index(path, &(&1.id == id))
        slot = Enum.at(path, i)
        previous = if i > 0, do: Enum.at(path, i - 1)
        following = Enum.at(path, i + 1)

        {constraint, scope, gap} =
          case {failure["scope"], previous, following} do
            {"incoming", nil, _} ->
              {{nil, key(slot)}, "initial", slot.start - stats.origin}

            {"incoming", p, _} ->
              {{key(p), key(slot)}, "between_service", slot.start - p.stop}

            {"outgoing", _, n} when n != nil ->
              {{key(slot), key(n)}, "between_service", n.start - slot.stop}

            {s, _, _} when s in ["outgoing", "terminal"] ->
              {key(slot), "terminal", stats.stop - slot.stop}

            {s, _, _} ->
              {key(slot), s, nil}
          end

        row =
          Map.merge(failure, %{
            "opportunity_id" => id,
            "starts_at_s" => slot.start,
            "scope" => scope,
            "gap_s" => gap || :null,
            "round" => stats.rounds
          })

        {MapSet.put(excluded, constraint), [row | history]}
      end)

    rejected = MapSet.new(failures, &elem(&1, 0))
    survivors = Enum.reject(path, &MapSet.member?(rejected, &1.id))

    repair(remaining - 1, excluded, choose, validate, %{
      stats
      | failures: history,
        retained_path: survivors
    })
  end
end
