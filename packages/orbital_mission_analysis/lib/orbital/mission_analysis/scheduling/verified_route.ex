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
    force = Map.get(options, :force_recompute, false)
    unless is_boolean(force), do: raise(ArgumentError, "force_recompute must be boolean")

    Orbital.MissionAnalysis.Support.ReplayCache.run(not force, fn ->
      case options[:audit_bookings] do
        nil ->
          run_search(
            asset,
            opportunities,
            runtime,
            options,
            separation,
            screen,
            replay,
            endpoints
          )

        bookings ->
          audit(
            asset,
            opportunities,
            runtime.requests,
            bookings,
            Map.fetch!(options, :audit_route),
            endpoints
          )
      end
    end)
  end

  defp run_search(asset, opportunities, runtime, options, separation, screen, replay, endpoints) do
    resources = runtime.initial_cache.resource

    reusable =
      not Map.get(options, :force_recompute, false) and
        (is_nil(resources) or
           Enum.all?(
             Map.get(resources.prepared, asset.id, []),
             &Orbital.MissionAnalysis.Resource.Model.reusable?/1
           ))

    # Discovery sessions and the sampler belong to the immutable job. Resource
    # and path sessions are prepared again on a stale rerun, so bind their values.
    binding =
      if reusable do
        path = runtime.initial_cache.path

        Orbital.MissionAnalysis.Support.ReplayCache.digest(
          {resources && resources.prepared, path && path.sessions}
        )
      end

    proofs =
      case options[:route_proofs] do
        {^binding, proofs} when reusable -> proofs
        _ -> %{}
      end

    repairs = Map.get(options, :max_repairs, 8)
    trials = Map.get(options, :max_trials, options[:max_rounds])
    origin = Orbital.Foundation.Epoch.to_seconds(runtime.policy.horizon.start)

    unless is_integer(repairs) and repairs in 1..1024 and
             (is_nil(trials) or (is_integer(trials) and trials > 0)),
           do:
             raise(
               ArgumentError,
               "expected 1..1024 max_repairs and an optional positive max_trials"
             )

    {slots, truncated} =
      slots(
        opportunities,
        runtime.requests,
        options.sites,
        runtime.policy.search_step_s,
        runtime.policy.max_candidate_starts
      )

    {screen_us, {slots, feasible, finish, probe}} = :timer.tc(fn -> screen.(slots) end)

    {dp_us, {relaxed, pruned}} =
      :timer.tc(fn ->
        select(
          slots,
          options.sites,
          asset.resource_budgets,
          separation,
          options.site_change_s,
          MapSet.new(),
          feasible,
          finish
        )
      end)

    preferred = MapSet.new(relaxed, &key/1)

    choose = fn path, tried, excluded ->
      extension(
        path,
        slots,
        preferred,
        tried,
        excluded,
        options,
        asset.resource_budgets,
        separation,
        feasible,
        finish
      )
    end

    validate = &validate(asset, &1, &2, endpoints)
    audit = options[:audit_route]
    check = fn path -> validate.(path, &replay.(&1, false)) end
    energy_check = fn path -> validate.(path, &replay.(&1, true)) end

    initial = %{
      probe: if(Map.get(options, :route_screens, true), do: probe),
      obsolete: options[:obsolete],
      probe_cache: runtime.initial_cache,
      energy_check: energy_check,
      probe_limit: 4 * repairs,
      probe_memo: %{},
      screen_refusals: [],
      audit_screens: Map.get(options, :audit_screens, false),
      failures: [],
      pruned: pruned,
      origin: origin,
      stop: Orbital.Foundation.Epoch.to_seconds(runtime.policy.horizon.stop),
      rounds: 0,
      accepted: 0,
      proposed: 0,
      attempted: MapSet.new(),
      unresolved: %{},
      stop_reason: nil,
      select_us: dp_us,
      replay_us: 0,
      memo: proofs,
      reusable: reusable,
      avoided: 0,
      replayed: 0
    }

    initial =
      case runtime.policy.assets[asset.id] do
        %{agility: %{dependent: true}} -> Map.put(initial, :path_dependent, true)
        _ -> initial
      end

    with {:ok, activities, decisions, balances, attitude, stats} <-
           extend(
             {repairs, trials},
             [],
             nil,
             MapSet.new(),
             MapSet.new(),
             choose,
             check,
             initial
           ) do
      actual =
        for a <- activities,
            do: %{
              "id" => a["opportunity_id"],
              "site" => runtime.requests[a["request_id"]].subject.id,
              "start_s" => a["starts_at_s"],
              "end_s" => a["ends_at_s"]
            }

      demand = Orbital.MissionAnalysis.Scheduling.SharedDemand.summary(actual, options.sites)

      relaxed_score =
        relaxed
        |> Enum.group_by(& &1.site)
        |> Enum.map(fn {site, rows} ->
          spec = options.sites[site]

          spec["priority"] *
            min(spec["demand_s"], Enum.sum(Enum.map(rows, &(&1.stop - &1.start))))
        end)
        |> Enum.sum()

      {:ok, activities, decisions, balances, attitude,
       %{
         "strategy" => "shared_site_demand",
         "demand" => demand,
         "relaxed_proposal_score" => relaxed_score,
         "verified_score" => demand["weighted_score"],
         "proposal_score_gap" => relaxed_score - demand["weighted_score"],
         "screen_refusals" => Enum.reverse(stats.screen_refusals),
         "screen_limit" => stats.probe_limit,
         "accepted_trials" => stats.accepted,
         "rejected_trials" => stats.rounds - stats.accepted,
         "status" => attitude["planning_status"],
         "trials" => [],
         "repair_failures" => Enum.reverse(stats.failures),
         "rounds" => stats.rounds,
         "truncated_starts" => truncated,
         "static_budget_pruned_labels" => stats.pruned,
         "unresolved" => stats.unresolved |> Enum.sort() |> Enum.map(&elem(&1, 1)),
         "stop_reason" => stats.stop_reason,
         "untried_screened_starts_at_bound" =>
           if(stats.stop_reason in ["trial_budget", "repair_budget"],
             do: length(slots) - MapSet.size(stats.attempted),
             else: 0
           ),
         "idle_status" => if(activities == [], do: attitude["planning_status"], else: :null),
         "timings_ms" => %{
           "arc_screen" => screen_us / 1000,
           "route_selection" => stats.select_us / 1000,
           "verification" => stats.replay_us / 1000
         },
         :audit_required => not is_nil(audit) and stats.accepted > 0,
         :route_proofs => if(reusable, do: {binding, stats.memo}, else: %{}),
         "verification_reused" => stats.avoided,
         "verification_performed" => stats.replayed,
         "proposed_count" => stats.proposed
       }}
    else
      {:obsolete, stats} ->
        proofs = if reusable, do: {binding, stats.memo}, else: %{}

        {:obsolete, proofs,
         %{
           "arc_screen" => screen_us / 1000,
           "route_selection" => stats.select_us / 1000,
           "verification" => stats.replay_us / 1000,
           "verification_reused" => stats.avoided,
           "verification_performed" => stats.replayed,
           "aborted_attempts" => 1
         }}

      error ->
        error
    end
  catch
    {:route_pointing_failed, why} -> {:error, {:route_pointing_failed, why}}
  end

  # The coordinator passes only validated winners. Reconstruct the exact
  # slots in a fresh worker so no trial cache can stand in for sampled replay.
  defp audit(asset, opportunities, requests, bookings, replay, endpoints) do
    windows = Map.new(opportunities, &{&1["id"], &1})

    path =
      Enum.map(bookings, fn b ->
        id = b["opportunity_id"]

        %{
          id: id,
          request: Map.fetch!(requests, b["request_id"]),
          start: b["starts_at_s"],
          stop: b["ends_at_s"],
          opportunity: Map.fetch!(windows, id)
        }
      end)

    Orbital.MissionAnalysis.Budget.time_stage("independent_route_replay", fn ->
      case validate(asset, path, replay, endpoints) do
        {:ok, activities, decisions, balances, att} ->
          {:ok, activities, decisions, balances, att,
           %{"status" => att["planning_status"], "timings_ms" => %{}}}

        {:error, why} ->
          {:error, {:standby_audit_disagreement, asset.id, why}}
      end
    end)
  end

  defp validate(asset, path, verify_route, endpoints) do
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

    with {:ok, activities, decisions, balances, attitude} <- verify_route.(bookings) do
      if attitude["planning_status"] == "supported" or path == [] do
        case endpoints.(activities) do
          {:ok, verified} ->
            resource =
              case attitude["resource_feasibility"] do
                %{"assets" => rows} -> rows
                other -> other
              end

            evidence = %{
              "activities" => verified,
              "transitions" => attitude["transitions"],
              "horizon" => attitude["horizon_coverage"],
              "resources" => resource
            }

            digest =
              evidence
              |> Orbital.MissionAnalysis.ReportData.encode()
              |> Orbital.MissionAnalysis.Support.ReplayCache.digest()
              |> Base.encode16(case: :lower)

            {:ok, verified, decisions, balances, Map.put(attitude, "physical_sha256", digest)}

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

  defp extension(
         path,
         slots,
         preferred,
         tried,
         excluded,
         options,
         budget,
         separation,
         feasible,
         finish
       ) do
    ids = MapSet.new(path, & &1.id)

    remaining =
      Enum.reduce(path, budget, fn s, b ->
        Enum.reduce(s.request.resource_costs, b, fn {k, v}, b -> Map.update!(b, k, &(&1 - v)) end)
      end)

    used =
      Enum.reduce(path, %{}, fn s, used ->
        Map.update(used, s.site, s.stop - s.start, &(&1 + s.stop - s.start))
      end)

    eligible =
      Enum.reject(slots, fn s ->
        MapSet.member?(ids, s.id) or MapSet.member?(excluded, key(s)) or
          MapSet.member?(tried, key(s)) or
          options.sites[s.site]["demand_s"] <= Map.get(used, s.site, 0)
      end)

    affordable =
      Enum.reject(eligible, fn s ->
        Enum.any?(s.request.resource_costs, fn {k, v} -> v > Map.get(remaining, k, 0) end)
      end)

    if affordable == [] and eligible != [] do
      :static_budget
    else
      Enum.reduce(affordable, nil, fn s, best ->
        spec = options.sites[s.site]

        score =
          min(s.stop - s.start, spec["demand_s"] - Map.get(used, s.site, 0)) * spec["priority"]

        span =
          case path do
            [] -> 0
            [first | _] -> max(0, first.start - s.start) + max(0, s.stop - List.last(path).stop)
          end

        rank =
          {if(path == [] or MapSet.member?(preferred, key(s)), do: 0, else: 1), -score, span,
           key(s)}

        if score > 0 and (is_nil(best) or rank < elem(best, 0)) do
          {before_s, after_s} = Enum.split_while(path, &(&1.start < s.start))
          prev = List.last(before_s)
          next = List.first(after_s)

          gap = fn a, b ->
            if a.site == b.site, do: separation, else: max(separation, options.site_change_s)
          end

          incoming =
            (is_nil(prev) or prev.stop + gap.(prev, s) <= s.start) and
              not MapSet.member?(excluded, {if(prev, do: key(prev)), key(s)}) and
              feasible.(prev, s)

          outgoing =
            if next,
              do:
                s.stop + gap.(s, next) <= next.start and
                  not MapSet.member?(excluded, {key(s), key(next)}) and feasible.(s, next),
              else: finish.(s)

          if incoming && outgoing, do: {rank, s, before_s ++ [s | after_s]}, else: best
        else
          best
        end
      end)
    end
  end

  defp extend(
         {max_repairs, max_trials} = limits,
         path,
         incumbent,
         tried,
         excluded,
         choose,
         validate,
         stats
       ) do
    {us, candidate} = :timer.tc(fn -> choose.(path, tried, excluded) end)
    stats = %{stats | select_us: stats.select_us + us}

    stop =
      cond do
        stats.obsolete && :atomics.get(stats.obsolete, 1) == 1 -> :obsolete
        candidate == nil -> "candidates_exhausted"
        candidate == :static_budget -> "static_budget"
        stats.rounds - stats.accepted >= max_repairs -> "repair_budget"
        max_trials != nil and stats.rounds >= max_trials -> "trial_budget"
        true -> nil
      end

    case stop do
      :obsolete ->
        {:obsolete, stats}

      reason when is_binary(reason) ->
        stats = %{stats | stop_reason: reason}
        {result, stats} = if incumbent, do: {incumbent, stats}, else: verify([], validate, stats)
        with {:ok, a, d, b, r} <- result, do: {:ok, a, d, b, r, stats}

      nil ->
        {_, slot, proposal} = candidate

        stats = %{stats | attempted: MapSet.put(stats.attempted, key(slot))}
        {result, stats} = check_extension(slot, proposal, validate, stats)

        case result do
          {:screened, edge, witness} ->
            row =
              Map.merge(witness, %{
                "candidate_opportunity_id" => slot.id,
                "candidate_starts_at_s" => slot.start
              })

            row = if stats.audit_screens, do: audit_refusal!(validate.(proposal), row), else: row
            stats = %{stats | screen_refusals: [row | stats.screen_refusals]}
            # An energy witness applies only to this draft. Unlike a failed
            # directed edge it cannot exclude any edge in a different prefix.
            excluded = if edge, do: MapSet.put(excluded, edge), else: excluded

            extend(
              limits,
              path,
              incumbent,
              MapSet.put(tried, key(slot)),
              excluded,
              choose,
              validate,
              stats
            )

          {:ok, _, _, _, _} ->
            extend(limits, proposal, result, MapSet.new(), excluded, choose, validate, %{
              stats
              | accepted: stats.accepted + 1,
                unresolved: Map.delete(stats.unresolved, key(slot))
            })

          {:error, reason} when elem(reason, 0) in [:booking_rejected, :bookings_rejected] ->
            failures =
              case reason do
                {:booking_rejected, id, failure} -> [{id, failure}]
                {:bookings_rejected, failures} -> failures
              end

            {excluded, history} = constraints(failures, proposal, excluded, stats)
            first = Enum.at(history, length(failures) - 1)

            refusal =
              Map.merge(first, %{
                "candidate_opportunity_id" => slot.id,
                "candidate_starts_at_s" => slot.start
              })

            stats = %{stats | unresolved: Map.put(stats.unresolved, key(slot), refusal)}

            extend(
              limits,
              path,
              incumbent,
              MapSet.put(tried, key(slot)),
              excluded,
              choose,
              validate,
              %{stats | failures: history}
            )

          error ->
            error
        end
    end
  end

  defp check_extension(slot, proposal, validate, stats) do
    screen? = not is_nil(stats.probe) and length(stats.screen_refusals) < stats.probe_limit

    case if(screen?, do: screen_extension(slot, proposal, stats), else: {nil, stats}) do
      {{edge, witness}, stats} ->
        {{:screened, edge, witness}, stats}

      {nil, stats} ->
        case verify(proposal, if(screen?, do: stats.energy_check, else: validate), stats) do
          {{:error, {:energy_screen, witness}}, stats} ->
            {{:screened, nil, witness}, stats}

          {result, stats} ->
            {result, %{stats | rounds: stats.rounds + 1, proposed: stats.proposed + 1}}
        end
    end
  end

  # A successful insertion replaces one edge by at most two. Rejections
  # constrain only the directed edge, never the slot under a new predecessor.
  defp screen_extension(slot, proposal, stats) do
    {prior, [_ | rest]} = Enum.split_while(proposal, &(&1.id != slot.id))
    edges = [{List.last(prior), slot}] ++ if(rest == [], do: [], else: [{slot, hd(rest)}])

    Enum.reduce_while(edges, {nil, stats}, fn {from, to}, {_, stats} ->
      edge = {if(from, do: key(from)), key(to)}

      {witness, stats} =
        case Map.fetch(stats.probe_memo, edge) do
          {:ok, value} ->
            {value, stats}

          :error ->
            {value, cache} =
              Orbital.MissionAnalysis.Budget.time_stage("extension_screen", fn ->
                stats.probe.(from, to, stats.probe_cache)
              end)

            {value,
             %{stats | probe_memo: Map.put(stats.probe_memo, edge, value), probe_cache: cache}}
        end

      if witness do
        row =
          Map.merge(witness, %{
            "scope" => if(to.id == slot.id, do: "incoming", else: "outgoing"),
            "from" => if(from, do: from.id, else: :null),
            "to" => to.id,
            "starts_at_s" => to.start
          })

        {:halt, {{edge, Orbital.MissionAnalysis.ReportData.encode(row)}, stats}}
      else
        {:cont, {nil, stats}}
      end
    end)
  end

  defp audit_refusal!({:error, {:bookings_rejected, failures}}, witness),
    do: Map.put(witness, "audit", Enum.map(failures, &elem(&1, 1)))

  defp audit_refusal!({:error, {:booking_rejected, _, failure}}, witness),
    do: Map.put(witness, "audit", [failure])

  defp audit_refusal!(_, _), do: raise("route screen disagreement")

  defp verify(path, validate, stats) do
    signature = Enum.map(path, &key/1)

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
             memo:
               cond do
                 not stats.reusable -> %{}
                 match?({:error, {:energy_screen, _}}, result) -> stats.memo
                 true -> Map.put(stats.memo, signature, compact_proof(result))
               end
         }}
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
      |> Map.take(
        ~w(planning_status path_status model_evaluation_count path_constraints physical_sha256 standby_certificates)
      )
      |> Map.put("resource_feasibility", resource)

    att =
      if is_map(att["path_constraints"]),
        do: Map.update!(att, "path_constraints", &Map.take(&1, ~w(rule_evaluation_count))),
        else: att

    {:ok, activities, [], balances, att}
  end

  defp compact_proof(result), do: result

  defp constraints(failures, path, excluded, stats) do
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

      # A different prefix changes the wheel impulse at both endpoints.
      excluded = if stats[:path_dependent], do: excluded, else: MapSet.put(excluded, constraint)
      {excluded, [row | history]}
    end)
  end
end
