defmodule Orbital.MissionAnalysis.Scheduling.Captures do
  @moduledoc false
  alias Orbital.MissionAnalysis.Scheduling.{SharedDemand, Inventory}
  alias Orbital.MissionAnalysis.Budget

  def prepare(
        %{inventory: specs, plan: %{"captures" => config}} = policy,
        rows,
        requests,
        separation,
        balances
      ) do
    priorities = config["priorities"]

    sites =
      Map.new(priorities, fn {id, _} ->
        r = requests[id]
        {r.subject.id, %{"priority" => r.value, "demand_s" => r.duration_s}}
      end)

    images = for row <- rows, is_map_key(priorities, row["request_id"]), do: row

    windows =
      for o <- images,
          r = requests[o["request_id"]],
          stop = o["starts_at_s"] + r.duration_s,
          stop <= o["ends_at_s"] do
        %{
          :costs => r.resource_costs,
          :credit => r.duration_s,
          "id" => o["id"],
          "asset" => o["asset_id"],
          "site" => r.subject.id,
          "start_s" => o["starts_at_s"],
          "end_s" => stop
        }
      end

    {path, trimmed} =
      Budget.time_stage("capture_proposal", fn ->
        SharedDemand.capture_route(
          windows,
          sites,
          config["site_change_s"],
          4,
          separation,
          balances
        )
      end)

    chosen = MapSet.new(path, & &1["id"])
    {selected, skipped} = Enum.split_with(images, &MapSet.member?(chosen, &1["id"]))

    proposals = Enum.map(selected, &proposal(&1, requests, priorities))

    alternatives =
      skipped
      |> Enum.filter(
        &(&1["starts_at_s"] + requests[&1["request_id"]].duration_s <= &1["ends_at_s"])
      )
      |> Enum.group_by(& &1["request_id"], &proposal(&1, requests, priorities))

    %{
      trimmed: trimmed,
      alternatives: alternatives,
      gap: max(config["site_change_s"], separation),
      last_capture: %{},
      pending: Enum.group_by(Enum.sort_by(proposals, & &1.start), & &1.asset),
      proposals: Map.new(proposals, &{&1.id, &1}),
      skipped: Enum.map(skipped, &SharedDemand.skipped_decision/1),
      guard: config["capture_guard_s"],
      sleeping: MapSet.new(),
      inventory: Map.new(specs, fn {id, s} -> {id, Inventory.new(s, policy.start)} end),
      stop: policy.stop
    }
  end

  def prepare(_, _, _, _, _), do: nil

  defp proposal(o, requests, priorities) do
    id = o["request_id"]
    start = o["starts_at_s"]
    stop = start + requests[id].duration_s
    priority = priorities[id]

    %{
      id: {:capture, o["id"]},
      start: start,
      stop: stop,
      asset: o["asset_id"],
      priority: priority,
      costs: requests[id].resource_costs,
      row: %{o | "ends_at_s" => stop},
      key: {-priority, :null, false, 0, stop, id}
    }
  end

  # Each site has exactly one request and one initial proposal. Consuming
  # its alternatives on refusal bounds the target to one additional trial.
  def reassign(c, refused, balances, radio, separation) do
    {options, remaining} = Map.pop(c.alternatives, refused.row["request_id"], [])
    c = %{c | alternatives: remaining}

    options
    |> Enum.filter(&(&1.start > refused.start))
    |> Enum.sort_by(&{&1.start, &1.asset, &1.id})
    |> Enum.find_value(fn p ->
      pending = Map.get(c.pending, p.asset, [])
      {before, later} = Enum.split_while(pending, &(&1.start < p.start))
      previous = List.last(before)
      last = if previous, do: previous.stop, else: c.last_capture[p.asset]
      link = radio[p.asset]

      if (is_nil(link) or elem(link, 0) + separation <= p.start) and
           (is_nil(last) or last + c.gap <= p.start) and
           (later == [] or p.stop + c.gap <= hd(later).start) do
        ordered = before ++ [p | later]

        if affordable_route?(ordered, balances[p.asset]) do
          c = put_in(c.pending[p.asset], ordered)
          {p, put_in(c.proposals[p.id], p)}
        end
      end
    end)
  end

  defp affordable_route?([], _), do: true

  defp affordable_route?([p | rest], balance) do
    case SharedDemand.reserve_costs(balance, p.costs) do
      nil -> false
      left -> affordable_route?(rest, left)
    end
  end

  def cap(nil, _, _, stop), do: stop

  def cap(c, p, priority, stop) do
    # Proposals are ordered, so a distant pass never scans the rest of the day.
    case Enum.reduce_while(Map.get(c.pending, p.w.asset, []), nil, fn next, _ ->
           cond do
             next.start >= stop + c.guard -> {:halt, nil}
             next.priority > priority -> {:halt, next}
             true -> {:cont, nil}
           end
         end) do
      nil -> stop
      next -> min(stop, floor(next.start - c.guard))
    end
  end

  def finish(nil, rows, counts, decisions), do: {{rows, counts}, decisions}

  def finish(c, rows, counts, decisions) do
    inventory =
      Budget.time_stage("capture_ledger", fn ->
        Map.new(c.inventory, fn {id, inv} -> {id, Inventory.report(inv, c.stop)} end)
      end)

    skipped = Enum.reject(c.skipped, &Map.has_key?(c.proposals, {:capture, &1["opportunity_id"]}))
    {{rows, counts, inventory}, skipped ++ decisions}
  end
end
