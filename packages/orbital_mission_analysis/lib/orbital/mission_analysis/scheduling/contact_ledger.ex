defmodule Orbital.MissionAnalysis.Scheduling.ContactLedger do
  @moduledoc "Link allocations and sampled inertial evidence for independent RF replay."
  alias Orbital.MissionAnalysis.Scheduling.{ContactPlan, Intervals}

  def build(%{plan: plan, start: a, stop: b}, bookings, requests, assets, sessions, state_at) do
    members = Map.new(requests, &{&1.id, &1})

    rows =
      Enum.map(bookings, fn row ->
        id = row["asset_id"]
        r = members[row["request_id"]]
        session = sessions[{id, r.id}]
        last = row["ends_at_s"]
        times = Enum.to_list(row["starts_at_s"]..(last - 1)//plan["sample_step_s"]) ++ [last]

        samples =
          for t <- times do
            {:ok, state} = state_at.(assets[id], t)
            Map.put(r.model.contact_sample(state, session), "epoch_s", t)
          end

        Map.merge(row, %{
          "samples" => samples,
          "min_margin_db" => Enum.min(Enum.map(samples, & &1["margin_db"])),
          "playback_bit" => if(r.parameters["from_storage"], do: row["volume_bit"], else: 0)
        })
      end)

    summarize(plan, rows, members, b - a)
  end

  def summarize(plan, rows, members, horizon) do
    by_demand = Enum.group_by(rows, & &1["demand_id"])

    demands =
      Map.new(plan["demands"], fn {id, d} ->
        booked = Map.get(by_demand, id, [])

        first = trunc(d["starts_at_s"])
        step = d["period_s"]

        partitions =
          Enum.group_by(booked, fn r -> first + div(r["starts_at_s"] - first, step) * step end)

        periods =
          for {a, b, target} <- ContactPlan.periods(d) do
            sums = totals(Map.get(partitions, a, []))
            actual = if d["kind"] == "link_s", do: sums["allocated_s"], else: sums["volume_bit"]

            Map.merge(sums, %{
              "starts_at_s" => a,
              "ends_at_s" => b,
              "target" => target,
              "unmet" => max(0, target - actual)
            })
          end

        gaps = gaps(d, booked)
        longest = Enum.max(Enum.map(gaps, & &1["length_s"]), fn -> 0 end)
        unmet = Enum.sum_by(periods, & &1["unmet"])

        {id,
         %{
           "kind" => d["kind"],
           "periods" => periods,
           "unmet" => unmet,
           "gaps" => gaps,
           "longest_gap_s" => longest,
           "met" => unmet == 0 and (is_nil(d["max_gap_s"]) or longest <= d["max_gap_s"])
         }}
      end)

    assets =
      owners(plan["assets"], "asset_id", rows, plan, demands, & &1["assets"], fn _, booked ->
        switches =
          for [x, y] <- Enum.chunk_every(booked, 2, 1, :discard),
              x["terminal_id"] != y["terminal_id"],
              do: y["activity_id"]

        %{"handovers" => switches}
      end)

    terminals =
      owners(
        plan["terminals"],
        "terminal_id",
        rows,
        plan,
        demands,
        fn d -> Enum.uniq(Enum.map(d["members"], &members[&1].subject.id)) end,
        fn t, booked ->
          busy = Enum.sum_by(booked, &(&1["teardown_to_s"] - &1["setup_from_s"]))
          events = Enum.flat_map(booked, &[{&1["setup_from_s"], 1}, {&1["teardown_to_s"], -1}])

          {_, peak} =
            Enum.reduce(Enum.sort(events), {0, 0}, fn {_, n}, {k, p} -> {k + n, max(p, k + n)} end)

          %{
            "antennas" => t["antennas"],
            "busy_s" => busy,
            "peak_occupancy" => peak,
            "utilisation" => busy / (horizon * t["antennas"])
          }
        end
      )

    %{"sessions" => rows, "demands" => demands, "assets" => assets, "terminals" => terminals}
  end

  defp owners(resources, key, rows, plan, demands, ids, extra) do
    by_id = Enum.group_by(rows, & &1[key])

    shares =
      for {id, d} <- plan["demands"], owners = ids.(d), owner <- owners, reduce: %{} do
        acc -> Map.update(acc, owner, [{id, length(owners)}], &[{id, length(owners)} | &1])
      end

    Map.new(resources, fn {owner, config} ->
      booked = Map.get(by_id, owner, [])
      pairs = Map.get(shares, owner, [])
      shared = for {id, n} <- pairs, n > 1, do: id
      unmet = for {id, 1} <- pairs, into: %{}, do: {id, Map.take(demands[id], ~w(kind unmet))}

      {owner,
       totals(booked)
       |> Map.merge(extra.(config, booked))
       |> Map.merge(%{"shared_demands" => Enum.sort(shared), "exclusive_demand" => unmet})}
    end)
  end

  defp totals(rows),
    do: %{
      "allocated_s" => Enum.sum_by(rows, &(&1["ends_at_s"] - &1["starts_at_s"])),
      "volume_bit" => Enum.sum_by(rows, & &1["volume_bit"]),
      "playback_bit" => Enum.sum_by(rows, & &1["playback_bit"])
    }

  defp gaps(d, rows) do
    a = d["starts_at_s"]
    b = d["ends_at_s"]
    ends = MapSet.new()

    {last, gaps} =
      Enum.reduce(rows, {a, []}, fn r, {last, acc} ->
        {r["ends_at_s"], Intervals.gap(last, r["starts_at_s"], a, b, ends, acc)}
      end)

    Intervals.gap(last, b, a, b, ends, gaps)
    |> Enum.reverse()
    |> Enum.map(fn g ->
      kind =
        cond do
          g["from"] == a ->
            "leading"

          g["to"] == b ->
            "trailing"

          floor((g["from"] - a) / d["period_s"]) < ceil((g["to"] - a) / d["period_s"]) - 1 ->
            "cross_period"

          true ->
            "interior"
        end

      %{g | "kind" => kind}
    end)
  end
end
