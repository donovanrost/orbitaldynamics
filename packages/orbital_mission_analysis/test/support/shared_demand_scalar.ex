defmodule Orbital.MissionAnalysis.Scheduling.SharedDemand.Scalar do
  @moduledoc false
  import Orbital.MissionAnalysis.Scheduling.SharedDemand, only: [reserve_costs: 2]
  @max_exact_labels 256

  def retain([], _, _), do: []
  def retain(path, _, nil), do: path

  def retain([first | _] = path, sites, {balances, alternatives}) do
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

  # On small contested fixtures an earlier spacecraft may need to give up a
  # locally better slot to a spacecraft with no alternative.
  def joint([], _, _, _, _, best, _), do: best

  def joint(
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

  def debit(ledger, path) do
    Enum.reduce(path, ledger, fn window, remaining ->
      Map.update!(remaining, window["site"], &max(0, &1 - duration(window)))
    end)
  end

  # Labels ending at the same window need distinct histories only for sites whose
  # total available service exceeds the remaining cap and which occur repeatedly.
  def route(rows, demand, sites, gaps) do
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
