defmodule Orbital.MissionVerification.PlanValidation.Contacts do
  @moduledoc "Audit RF reservations, link samples, period credits and resource occupancy without running the scheduler."
  alias Orbital.MissionVerification.PlanValidation.{Checker, Radio, Delivery}
  import Orbital.MissionVerification.PlanValidation.Radio, only: [check!: 2]

  # Reconstruct the effective bus loads from hardware and the declared clock.
  # The replay must not infer them from the saved resource samples.
  def resource_inputs(
        %{
          "study" => %{"contact_plan" => _, "path_constraints" => %{"assets" => paths}},
          "mission" => m
        } = inputs
      ) do
    Enum.reduce(Enum.filter(m["assets"], &Map.has_key?(paths, &1["id"])), inputs, fn asset, acc ->
      h = asset["payloads"]["transceiver"]
      camera = asset["payloads"]["imaging"]
      idle = h["idle_power_w"] + (camera["idle_power_w"] || 0)

      update_in(acc, ["study", "path_constraints", "assets", asset["id"]], fn path ->
        modes =
          Map.new(path["modes"], fn {key, bus} -> {key, load(bus, idle, 0)} end)

        requests = Map.new(m["requests"], &{&1["id"], &1})

        {modes, bindings, _} =
          Enum.reduce(Enum.sort(path["activity_modes"]), {modes, %{}, %{}}, fn {id, base},
                                                                               {modes, bindings,
                                                                                seen} ->
            params = activity_load(modes[base], requests[id], camera, h)
            key = {base, params}
            name = Map.get(seen, key, "activity_load_#{map_size(seen)}")
            {Map.put(modes, name, params), Map.put(bindings, id, name), Map.put(seen, key, name)}
          end)

        %{path | "modes" => modes, "activity_modes" => bindings}
      end)
    end)
  end

  def resource_inputs(inputs), do: inputs

  defp activity_load(mode, %{"model" => "imaging"} = request, camera, _) do
    rate = Delivery.volume(camera) / request["duration_s"]

    load(mode, camera["imaging_power_w"] - camera["idle_power_w"], rate)
    |> Map.put("imaging_behavior", "enabled")
  end

  defp activity_load(mode, request, _, h) do
    p = request["parameters"]
    dir = p["direction"]
    tx = p["transmission"]
    rate = hd(tx["symbol_rates_sps"]) * tx["net_bits_per_symbol"]

    params =
      load(
        mode,
        h[dir <> "_power_w"] - h["idle_power_w"],
        if(dir == "receive", do: rate, else: 0)
      )
      |> Map.put("transceiver_direction", dir)

    if p["from_storage"],
      do: Map.update(params, "delivery_rate_bit_s", rate, &(&1 + rate)),
      else: params
  end

  defp load(bus, power, rate) do
    result =
      bus
      |> Map.update("power_load_w", power, &(&1 + power))
      |> Map.update("data_rate_bit_s", rate, &(&1 + rate))

    if bus["payload_power_as_heat"],
      do: Map.update(result, "thermal_heat_w", power, &(&1 + power)),
      else: result
  end

  def snapshot(inputs, report, label) do
    case verify(inputs, report) do
      :ok -> []
      {:error, message} -> [Checker.issue("contact_allocation", label, message)]
    end
  end

  def verify(%{"mission" => m, "study" => study}, report) do
    plan = study["contact_plan"]
    ledger = report["contact_allocation"]

    if plan || ledger || Enum.any?(m["requests"], &(&1["model"] == "transceiver")) do
      audit!(m, study, plan, ledger, report)
    end

    :ok
  rescue
    _ -> {:error, "malformed_contact_evidence"}
  catch
    {:contact_check, name} -> {:error, name}
  end

  defp audit!(m, study, plan, ledger, report) do
    rows = ledger["sessions"]
    counts = ledger["attempts"]

    check!(
      "retry_policy",
      is_integer(plan["retry_step_s"]) and plan["retry_step_s"] > 0 and
        is_integer(plan["max_retries"]) and plan["max_retries"] >= 0 and
        is_integer(counts["refusals"]) and is_integer(counts["retries"]) and
        counts["refusals"] >= counts["retries"] and counts["retries"] >= 0
    )

    stations = plan["terminals"]
    ds = plan["demands"]
    assets = Map.new(m["assets"], &{&1["id"], &1})
    requests = Map.new(m["requests"], &{&1["id"], &1})

    if plan["captures"] do
      balances = report["remaining_resource_budgets"]

      check!(
        "capture_budget",
        is_map(balances) and
          Checker.static(m["assets"], m["requests"], report["activities"], balances, "contacts") ==
            []
      )

      Delivery.check!(m, study, report, requests)
    else
      check!(
        "session_binding",
        Enum.all?(m["requests"], &(&1["model"] == "transceiver")) and is_nil(ledger["inventory"])
      )
    end

    radios = Map.filter(requests, fn {_, q} -> q["model"] == "transceiver" end)
    radio_acts = Enum.filter(report["activities"], &Map.has_key?(radios, &1["request_id"]))
    acts = Map.new(radio_acts, &{&1["id"], &1})

    check!(
      "session_binding",
      length(rows) == length(radio_acts) and
        Enum.sort(Enum.map(rows, & &1["activity_id"])) == Enum.sort(Map.keys(acts))
    )

    check!(
      "session_binding",
      Enum.sort(Enum.flat_map(ds, fn {_, d} -> d["members"] end)) == Enum.sort(Map.keys(radios))
    )

    check!("session_binding", Enum.sort(Map.keys(assets)) == Enum.sort(Map.keys(plan["assets"])))
    check!("session_binding", is_nil(study["scheduling"]))

    check!(
      "session_binding",
      Enum.all?(pairs(rows), fn [a, b] -> a["starts_at_s"] <= b["starts_at_s"] end)
    )

    h = study["horizon"]

    check!(
      "session_binding",
      is_integer(plan["sample_step_s"]) and plan["sample_step_s"] > 0 and map_size(ds) > 0
    )

    check!(
      "session_binding",
      length(m["requests"]) == map_size(requests) and length(m["assets"]) == map_size(assets)
    )

    for {_, d} <- ds do
      if d["kind"] == "delivery" do
        check!(
          "delivery_contract",
          is_map(plan["captures"]) and match?([_], d["assets"]) and
            is_integer(d["deliver_within_s"]) and
            d["deliver_within_s"] > 0 and d["starts_at_s"] == h["starts_at_s"] and
            d["ends_at_s"] == h["ends_at_s"] and
            Enum.all?(~w(period_s amount max_gap_s), &(not Map.has_key?(d, &1)))
        )
      else
        check!(
          "session_bounds",
          Enum.all?(~w(period_s min_gap_s min_session_s max_session_s), &is_integer(d[&1]))
        )

        check!("session_bounds", is_number(d["amount"]) and d["min_session_s"] <= d["period_s"])
      end

      check!(
        "session_binding",
        is_boolean(d["from_storage"]) and d["direction"] in ~w(receive transmit)
      )

      check!("session_binding", is_number(d["priority"]) and d["priority"] >= 0)

      check!(
        "session_bounds",
        is_number(d["starts_at_s"]) and is_number(d["ends_at_s"]) and
          trunc(d["starts_at_s"]) == d["starts_at_s"] and trunc(d["ends_at_s"]) == d["ends_at_s"]
      )

      check!(
        "session_bounds",
        d["starts_at_s"] >= h["starts_at_s"] and d["ends_at_s"] <= h["ends_at_s"] and
          d["ends_at_s"] - d["starts_at_s"] >= d["min_session_s"]
      )

      check!(
        "cadence",
        not Map.has_key?(d, "max_gap_s") or (is_integer(d["max_gap_s"]) and d["max_gap_s"] >= 0)
      )

      check!(
        "session_bounds",
        (d["kind"] == "delivery" or
           (d["kind"] in ~w(link_s volume_bit) and d["amount"] > 0 and is_integer(d["period_s"]) and
              d["period_s"] > 0)) and
          Enum.all?(~w(min_session_s max_session_s min_gap_s), &is_integer(d[&1])) and
          d["min_gap_s"] >= 0 and d["min_session_s"] > 0 and
          d["max_session_s"] >= d["min_session_s"]
      )

      check!(
        "session_binding",
        d["assets"] != [] and d["assets"] -- Map.keys(assets) == [] and d["members"] != []
      )

      for member <- d["members"] do
        q = requests[member]

        check!(
          "session_binding",
          q["model"] == "transceiver" and q["value"] == d["priority"] and
            q["duration_s"] == d["min_session_s"] and q["starts_at_s"] == d["starts_at_s"] and
            q["ends_at_s"] == d["ends_at_s"] and q["parameters"]["direction"] == d["direction"] and
            Map.get(q["parameters"], "from_storage", false) == d["from_storage"]
        )

        check!("session_binding", Map.has_key?(stations, q["target"]["id"]))
      end
    end

    check!(
      "period_ledger",
      Enum.sum_by(ds, fn {_, d} ->
        ceil(
          (d["ends_at_s"] - d["starts_at_s"]) /
            (d["period_s"] || d["ends_at_s"] - d["starts_at_s"])
        )
      end) <=
        100_000
    )

    for {_, qs} <- Enum.group_by(m["requests"], & &1["target"]["id"]),
        do: check!("session_binding", length(Enum.uniq_by(qs, & &1["target"])) == 1)

    for row <- rows do
      check!("session_binding", is_integer(row["scarcity"]) and row["scarcity"] >= 1)
      act = acts[row["activity_id"]]
      d = ds[row["demand_id"]]
      q = requests[row["request_id"]]
      id = row["asset_id"]
      t = stations[row["terminal_id"]]
      a = row["starts_at_s"]
      b = row["ends_at_s"]

      check!(
        "session_binding",
        Enum.all?(~w(asset_id request_id starts_at_s ends_at_s), &(act[&1] == row[&1]))
      )

      check!(
        "session_binding",
        row["terminal_id"] == q["target"]["id"] and id in d["assets"] and q["id"] in d["members"]
      )

      check!(
        "session_bounds",
        is_integer(a) and is_integer(b) and a >= d["starts_at_s"] and b <= d["ends_at_s"] and
          b - a >= d["min_session_s"] and b - a <= d["max_session_s"]
      )

      check!(
        "session_bounds",
        d["kind"] == "delivery" or
          div(a - trunc(d["starts_at_s"]), d["period_s"]) ==
            div(b - 1 - trunc(d["starts_at_s"]), d["period_s"])
      )

      check!(
        "lane_occupancy",
        row["setup_from_s"] == a - t["setup_s"] and row["teardown_to_s"] == b + t["teardown_s"] and
          row["setup_from_s"] >= h["starts_at_s"] and row["teardown_to_s"] <= h["ends_at_s"]
      )

      mount = study["attitude"]["assets"][id]["pointing_configurations"]["transceiver"]

      bits =
        Radio.check!(row, q, assets[id]["payloads"]["transceiver"], plan["sample_step_s"], mount)

      check!(
        "volume",
        row["volume_bit"] == bits
      )

      check!(
        "recorder_playback",
        row["playback_bit"] == if(d["from_storage"], do: bits, else: 0)
      )
    end

    for {asset, stats} <- ledger["assets"], stats["playback_bit"] > 0 do
      [recorder] =
        Enum.filter(study["resources"]["assets"][asset], &(&1["model"] == "data_storage"))

      models = report["attitude_planning"]["resource_feasibility"]["assets"][asset]["models"]
      [saved] = Enum.filter(models, &(&1["id"] == recorder["id"]))

      check!(
        "recorder_playback",
        saved["levels"] != [] and
          Enum.all?(saved["levels"], fn level ->
            abs(level["final_state"]["delivered_bit"] - stats["playback_bit"]) <=
              max(1.0e-5, stats["playback_bit"] * 1.0e-10)
          end)
      )
    end

    grouped = Enum.group_by(rows, & &1["demand_id"])
    check!("period_ledger", MapSet.new(Map.keys(ds)) == MapSet.new(Map.keys(ledger["demands"])))
    for {id, d} <- ds, do: demand!(d, Map.get(grouped, id, []), ledger["demands"][id])
    owners!(plan, ledger, requests, rows, "assets", "asset_id", m["asset_separation_s"])

    owners!(
      plan,
      ledger,
      requests,
      rows,
      "terminals",
      "terminal_id",
      floor(h["ends_at_s"]) - ceil(h["starts_at_s"])
    )
  end

  defp demand!(%{"kind" => "delivery"} = d, rows, _) do
    for [x, y] <- pairs(rows),
        do: check!("session_bounds", y["starts_at_s"] - x["ends_at_s"] >= d["min_gap_s"])
  end

  defp demand!(d, rows, saved) do
    first = trunc(d["starts_at_s"])
    last = trunc(d["ends_at_s"])
    step = d["period_s"]

    for [x, y] <- pairs(rows),
        do: check!("session_bounds", y["starts_at_s"] - x["ends_at_s"] >= d["min_gap_s"])

    starts = Enum.map(rows, & &1["starts_at_s"]) ++ [last]
    stops = [first | Enum.map(rows, & &1["ends_at_s"])]

    gaps =
      for {a, b} <- Enum.zip(stops, starts), b > a do
        kind =
          cond do
            a == first -> "leading"
            b == last -> "trailing"
            div(a - first, step) != div(b - first - 1, step) -> "cross_period"
            true -> "interior"
          end

        %{"kind" => kind, "from" => a, "to" => b, "length_s" => b - a}
      end

    longest = Enum.max([0 | Enum.map(gaps, & &1["length_s"])])

    {periods, []} =
      Enum.map_reduce(first..(last - 1)//step, rows, fn a, pending ->
        b = min(last, a + step)
        {current, pending} = Enum.split_while(pending, &(&1["starts_at_s"] < b))
        credited = totals(current)
        amount = d["amount"] * (b - a) / step
        actual = credited[if(d["kind"] == "volume_bit", do: "volume_bit", else: "allocated_s")]

        {Map.merge(credited, %{
           "starts_at_s" => a,
           "ends_at_s" => b,
           "target" => amount,
           "unmet" => max(0, amount - actual)
         }), pending}
      end)

    missing = Enum.sum_by(periods, & &1["unmet"])
    met = missing == 0 and (is_nil(d["max_gap_s"]) or longest <= d["max_gap_s"])

    check!(
      "cadence",
      saved["gaps"] == gaps and saved["longest_gap_s"] == longest and saved["met"] == met
    )

    check!(
      "period_ledger",
      saved["periods"] == periods and saved["kind"] == d["kind"] and saved["unmet"] == missing
    )
  end

  defp owners!(plan, ledger, requests, rows, key, field, limit) do
    check!("owner_totals", Enum.sort(Map.keys(plan[key])) == Enum.sort(Map.keys(ledger[key])))
    grouped = Enum.group_by(rows, & &1[field])

    for {id, config} <- plan[key] do
      booked = Map.get(grouped, id, [])

      stats =
        if key == "assets",
          do: asset!(config, booked, limit),
          else: terminal!(config, booked, limit)

      ownership =
        for {name, d} <- plan["demands"],
            owners =
              if(key == "assets",
                do: d["assets"],
                else: Enum.uniq(Enum.map(d["members"], &requests[&1]["target"]["id"]))
              ),
            id in owners,
            do: {name, length(owners)}

      exclusive =
        for {name, 1} <- ownership,
            into: %{},
            do: {name, Map.take(ledger["demands"][name], ~w(kind unmet))}

      shared = for {name, n} <- ownership, n > 1, do: name

      check!(
        "owner_totals",
        ledger[key][id] ==
          Map.merge(Map.merge(stats, totals(booked)), %{
            "exclusive_demand" => exclusive,
            "shared_demands" => Enum.sort(shared)
          })
      )
    end
  end

  defp asset!(c, rows, separation) do
    check!(
      "asset_exclusivity",
      c["links"] == 1 and is_integer(c["handover_s"]) and c["handover_s"] >= 0
    )

    for [a, b] <- pairs(rows) do
      gap = if a["terminal_id"] == b["terminal_id"], do: 0, else: c["handover_s"]
      check!("asset_exclusivity", b["starts_at_s"] >= a["ends_at_s"] + max(gap, separation))
    end

    %{
      "handovers" =>
        for([a, b] <- pairs(rows), a["terminal_id"] != b["terminal_id"], do: b["activity_id"])
    }
  end

  defp terminal!(c, rows, horizon) do
    n = c["antennas"]
    check!("lane_occupancy", is_integer(c["setup_s"]) and is_integer(c["teardown_s"]))

    check!(
      "lane_occupancy",
      is_integer(n) and n >= 1 and c["setup_s"] >= 0 and c["teardown_s"] >= 0
    )

    {_, peak} =
      Enum.reduce(rows, {%{}, 0}, fn r, {ends, peak} ->
        active = Map.reject(ends, fn {_, t} -> t <= r["setup_from_s"] end)
        check!("lane_occupancy", map_size(active) < n)
        check!("lane_assignment", r["lane"] === Enum.find(1..n, &(not Map.has_key?(active, &1))))
        {Map.put(active, r["lane"], r["teardown_to_s"]), max(peak, map_size(active) + 1)}
      end)

    busy = totals(rows)["allocated_s"] + length(rows) * (c["setup_s"] + c["teardown_s"])

    %{
      "antennas" => n,
      "peak_occupancy" => peak,
      "busy_s" => busy,
      "utilisation" => busy / (horizon * n)
    }
  end

  defp pairs(rows), do: Enum.chunk_every(rows, 2, 1, :discard)

  defp totals(rows) do
    Enum.reduce(rows, %{"volume_bit" => 0, "playback_bit" => 0, "allocated_s" => 0}, fn r, t ->
      %{
        "volume_bit" => t["volume_bit"] + r["volume_bit"],
        "playback_bit" => t["playback_bit"] + r["playback_bit"],
        "allocated_s" => t["allocated_s"] + (r["ends_at_s"] - r["starts_at_s"])
      }
    end)
  end
end
