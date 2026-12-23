defmodule Orbital.MissionAnalysis.Scheduling.Captures do
  @moduledoc false
  alias Orbital.MissionAnalysis.Scheduling.{SharedDemand, Inventory}
  alias Orbital.MissionAnalysis.Budget

  def prepare(
        %{inventory: specs, plan: %{"captures" => config}} = policy,
        rows,
        requests,
        separation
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
          "id" => o["id"],
          "asset" => o["asset_id"],
          "site" => r.subject.id,
          "start_s" => o["starts_at_s"],
          "end_s" => stop
        }
      end

    plan =
      Budget.time_stage("capture_proposal", fn ->
        SharedDemand.plan!(windows, sites, config["site_change_s"], 4, separation)
      end)

    chosen = MapSet.new(plan["selected"])
    {selected, skipped} = Enum.split_with(images, &MapSet.member?(chosen, &1["id"]))

    proposals =
      for o <- selected do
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
          row: %{o | "ends_at_s" => stop},
          key: {-priority, :null, false, 0, stop, id}
        }
      end

    %{
      pending: Enum.group_by(Enum.sort_by(proposals, & &1.start), & &1.asset),
      proposals: Map.new(proposals, &{&1.id, &1}),
      skipped: Enum.map(skipped, &SharedDemand.skipped_decision/1),
      guard: config["capture_guard_s"],
      busy: %{},
      sleeping: MapSet.new(),
      inventory: Map.new(specs, fn {id, s} -> {id, Inventory.new(s, policy.start)} end),
      stop: policy.stop
    }
  end

  def prepare(_, _, _, _), do: nil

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

    {{rows, counts, inventory}, c.skipped ++ decisions}
  end
end
