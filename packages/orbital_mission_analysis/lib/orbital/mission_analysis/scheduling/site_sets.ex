defmodule Orbital.MissionAnalysis.Scheduling.SiteSets do
  @moduledoc false
  alias Orbital.MissionAnalysis.{Budget, Scheduling.SiteService}

  # One pending start per opportunity, even for long windows. A cell owns a
  # tentative evaluator state until the whole group clears every sample.
  def run(
        rows,
        requests,
        assets,
        sessions,
        options,
        separation,
        state_at,
        initial,
        evaluate,
        rollback \\ &discard/2
      ) do
    origins =
      Enum.reduce(requests, %{}, fn {_, r}, m ->
        Map.update(m, r.subject.id, r.starts_at_s, &min(&1, r.starts_at_s))
      end)

    remaining = Map.new(options.sites, fn {id, s} -> {id, s["service"]["seconds"]} end)

    context = %{
      requests: requests,
      assets: assets,
      sessions: sessions,
      options: options,
      separation: separation,
      state_at: state_at,
      evaluate: {evaluate, rollback}
    }

    queue =
      Enum.reduce(rows, :gb_trees.empty(), fn row, q ->
        r = requests[row["request_id"]]
        site = r.subject.id
        origin = origins[site]
        index = ceil((row["starts_at_s"] - origin) / r.duration_s)

        enqueue(
          q,
          {origin, index, r.duration_s, -options.sites[site]["priority"], site},
          row,
          remaining
        )
      end)

    walk(queue, remaining, %{}, initial, context)
  end

  defp enqueue(q, {origin, index, d, p, site} = slot, row, remaining) do
    t = origin + index * d

    if p < 0 and remaining[site] > 0 and t + d <= row["ends_at_s"] do
      key = {t, p, site}

      case :gb_trees.lookup(key, q) do
        :none -> :gb_trees.insert(key, {slot, [row]}, q)
        {:value, {_, rows}} -> :gb_trees.update(key, {slot, [row | rows]}, q)
      end
    else
      q
    end
  end

  defp walk(queue, remaining, last, state, ctx) do
    if :gb_trees.is_empty(queue) do
      state
    else
      {{t, p, site}, {{origin, index, d, _, _}, rows}, q} = :gb_trees.take_smallest(queue)

      result =
        if remaining[site] > 0 do
          Budget.time_stage("site_cells", fn -> cell(t, d, site, rows, last, state, ctx) end)
        else
          {:ok, state, []}
        end

      case result do
        {:ok, next, chosen} ->
          remaining =
            if chosen == [], do: remaining, else: Map.update!(remaining, site, &max(0, &1 - d))

          last =
            Enum.reduce(chosen, last, fn row, m -> Map.put(m, row["asset_id"], {site, t + d}) end)

          q =
            Enum.reduce(
              rows -- chosen,
              q,
              &enqueue(&2, {origin, index + 1, d, p, site}, &1, remaining)
            )

          walk(q, remaining, last, next, ctx)

        error ->
          error
      end
    end
  end

  defp cell(t, d, site, rows, last, {:ok, _, _, balances, _} = state, ctx) do
    ts = SiteService.times(t, t + d)
    request = ctx.requests[hd(rows)["request_id"]]
    target = request.model.site_service(request)["target"]["value"]
    # A single short sample rules out the entire cell. Screen the first
    # instant before propagating the rest of an otherwise impossible set.
    candidates =
      for row <- rows,
          id = row["asset_id"],
          r = ctx.requests[row["request_id"]],
          ready?(last[id], site, t, ctx),
          Enum.all?(r.resource_costs, fn {k, v} -> Map.get(balances[id], k, 0) >= v end) do
        session = ctx.sessions[{id, r.id}]
        [{v, _}] = SiteService.samples(r, ctx.assets[id], session, [t], ctx.state_at)
        {v, id, r, session, row}
      end

    ranked =
      if Enum.sum_by(candidates, &elem(&1, 0)) >= target do
        for {first, id, r, session, row} <- candidates,
            values = [
              first
              | Enum.map(
                  SiteService.samples(r, ctx.assets[id], session, tl(ts), ctx.state_at),
                  &elem(&1, 0)
                )
            ],
            Enum.max(values) > 0 do
          {-Enum.min(values), id, row["id"], row, values}
        end
        |> Enum.sort()
        |> Enum.uniq_by(&elem(&1, 1))
      else
        []
      end

    if ranked != [] and
         covered?(Enum.zip_with(Enum.map(ranked, &elem(&1, 4)), &Enum.sum/1), target) do
      stage(
        ranked,
        t,
        t + d,
        target,
        List.duplicate(0.0, length(ts)),
        [],
        state,
        state,
        ctx.evaluate
      )
    else
      {:ok, state, []}
    end
  end

  defp ready?(nil, _, _, _), do: true

  defp ready?({prior, stop}, site, t, ctx),
    do: t >= stop + max(ctx.separation, if(prior == site, do: 0, else: ctx.options.site_change_s))

  defp covered?(values, target), do: Enum.all?(values, &(&1 >= target))

  defp discard(cache, _), do: cache

  defp stage([], _, _, _, _, _, {:ok, a, b, c, cache}, {:ok, _, _, _, trial}, {_, rollback}) do
    # Work counters live outside the speculative state. Preserve the local
    # model evaluation count too, without carrying over route proofs.
    {:ok, {:ok, a, b, c, rollback.(cache, trial)}, []}
  end

  defp stage([{_, _, _, row, values} | rest], a, b, target, sum, chosen, initial, state, evaluate) do
    fixed = %{row | "starts_at_s" => a, "ends_at_s" => b}

    case elem(evaluate, 0).(fixed, state) do
      {:cont, {:ok, _, [%{"reason" => "selected"} | _], _, _} = next} ->
        sum = Enum.zip_with(sum, values, &+/2)

        if covered?(sum, target),
          do: {:ok, next, [row | chosen]},
          else: stage(rest, a, b, target, sum, [row | chosen], initial, next, evaluate)

      {:cont, {:ok, acts, [_ | decisions], balances, cache}} ->
        # Skip expensive physical trials once even all remaining beams fall short.
        possible =
          Enum.reduce_while(rest, sum, fn {_, _, _, _, vs}, acc ->
            next = Enum.zip_with(acc, vs, &+/2)
            if covered?(next, target), do: {:halt, next}, else: {:cont, next}
          end)

        stage(
          if(covered?(possible, target), do: rest, else: []),
          a,
          b,
          target,
          sum,
          chosen,
          initial,
          {:ok, acts, decisions, balances, cache},
          evaluate
        )

      {:halt, error} ->
        error
    end
  end
end
