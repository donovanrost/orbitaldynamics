defmodule Orbital.MissionVerification.PlanValidation.Delivery do
  @moduledoc "Reconstruct product boundaries from hardware and match them against the recorded service curve."
  import Orbital.MissionVerification.PlanValidation.Radio, only: [check!: 2]
  alias Orbital.MissionVerification.PlanValidation.JointAttitude

  def volume(h),
    do: h["columns"] * h["rows"] * h["bits_per_sample"] / Map.get(h, "compression_ratio", 1)

  def check!(m, s, r, requests) do
    s = Orbital.MissionVerification.PlanValidation.DataStorage.with_operations!(s)
    plan = s["contact_plan"]
    ledger = r["contact_allocation"]
    priorities = plan["captures"]["priorities"]
    images = for {id, q} <- requests, q["model"] == "imaging", do: id

    check!(
      "capture_binding",
      Enum.all?(requests, fn {_, q} -> q["model"] in ~w(imaging transceiver) end) and
        length(Enum.uniq_by(images, &requests[&1]["target"]["id"])) == length(images)
    )

    check!(
      "capture_binding",
      images != [] and Enum.sort(images) == Enum.sort(Map.keys(priorities)) and
        Enum.all?(Map.values(priorities), &(is_integer(&1) and &1 >= 0))
    )

    acts = r["activities"]

    check!(
      "capture_binding",
      length(Enum.uniq_by(acts, & &1["id"])) == length(acts) and
        Enum.all?(acts, &Map.has_key?(requests, &1["request_id"]))
    )

    collected = for a <- acts, Map.has_key?(priorities, a["request_id"]), do: a["request_id"]
    check!("capture_binding", length(collected) == length(Enum.uniq(collected)))
    by_asset = Enum.group_by(acts, & &1["asset_id"])

    check!(
      "delivery_ownership",
      MapSet.new(Map.keys(ledger["inventory"])) == MapSet.new(m["assets"], & &1["id"]) and
        Map.keys(by_asset) -- Map.keys(ledger["inventory"]) == []
    )

    for asset <- m["assets"] do
      id = asset["id"]
      ds = for {k, d} <- plan["demands"], id in d["assets"], do: {k, d}

      check!(
        "delivery_ownership",
        ds != [] and
          Enum.all?(ds, fn {_, d} ->
            d["from_storage"] == true and d["direction"] == "transmit" and
              (d["kind"] != "delivery" or length(ds) == 1)
          end)
      )

      delay = Enum.find_value(ds, fn {_, d} -> d["deliver_within_s"] end)
      [rec] = Enum.filter(s["resources"]["assets"][id], &(&1["model"] == "data_storage"))
      cfg = rec["configuration"]

      check!(
        "recorder_inputs",
        Map.get(cfg, "initial_bit", 0) >= 0 and
          Map.get(cfg, "initial_bit", 0) <= cfg["capacity_bit"] and
          Map.get(cfg, "downlink_contacts", []) == [] and
          Enum.all?(Map.get(cfg, "phase_data_rate_bit_s", %{}), fn {_, rate} -> rate == 0 end) and
          Enum.all?(s["path_constraints"]["assets"][id]["modes"], fn {_, mode} ->
            Map.get(mode, "data_rate_bit_s", 0) == 0 and
              Map.get(mode, "delivery_rate_bit_s", 0) == 0
          end)
      )

      events = Enum.sort_by(Map.get(by_asset, id, []), & &1["starts_at_s"])
      history = ledger["inventory"][id]
      frame = volume(asset["payloads"]["imaging"])
      check!("joint_frame_bits", frame > 0 and frame == trunc(frame))
      inputs = %{"mission" => m, "study" => s}
      JointAttitude.check!(inputs, r, id, events, requests)
      initial = Map.get(cfg, "initial_bit", 0)
      start = s["horizon"]["starts_at_s"]
      horizon = s["horizon"]["ends_at_s"]

      saved =
        Enum.find(
          r["attitude_planning"]["resource_feasibility"]["assets"][id]["models"],
          &(&1["id"] == rec["id"])
        )

      recorder = %{
        initial: initial,
        frame: frame,
        config: cfg,
        start: start,
        horizon: horizon,
        delay: delay
      }

      check_balance!(events, requests, recorder, history, saved)
      products = products!(events, requests, priorities, recorder, history)
      summary = check_totals!(products, history)

      if delay do
        [{key, _}] = ds

        expected =
          Map.merge(summary, %{
            "kind" => "delivery",
            "met" =>
              case {summary["late_bit"], summary["censored_pending_bit"]} do
                {late, _} when late > 0 -> false
                {_, pending} when pending > 0 -> :null
                _ -> true
              end,
            "unmet" => summary["late_bit"]
          })

        check!("delivery_deadline", ledger["demands"][key] == expected)
      end
    end
  end

  defp check_balance!(events, requests, recorder, history, saved) do
    %{config: cfg, initial: initial, start: start, frame: frame} = recorder

    {backlog, _} =
      Enum.map_reduce(events, initial, fn act, stored ->
        q = requests[act["request_id"]]
        dt = act["ends_at_s"] - act["starts_at_s"]

        next =
          case q["model"] do
            "imaging" ->
              check!(
                "capture_binding",
                abs(dt - q["duration_s"]) < 1.0e-6 and
                  frame / q["duration_s"] <= cfg["max_write_bit_s"]
              )

              stored + frame

            "transceiver" ->
              rate = rate(q)
              check!("recorder_read_rate", rate <= cfg["max_read_bit_s"])
              stored - rate * dt
          end

        check!("recorder_overflow", next <= cfg["capacity_bit"] - Map.get(cfg, "reserve_bit", 0))
        check!("delivery_before_capture", next >= 0)
        {[act["ends_at_s"], next], next}
      end)

    if events != [] do
      [_, last] = List.last(backlog)

      check!(
        "recorder_balance",
        saved["levels"] != [] and
          Enum.all?(saved["levels"], fn l ->
            state = l["final_state"]

            abs(state["stored_bit"] - last) <= max(1.0e-5, cfg["capacity_bit"] * 1.0e-10) and
              state["lost_bit"] == 0
          end)
      )
    end

    check!("recorder_backlog", history["backlog_s_bit"] == [[start, initial] | backlog])
  end

  defp products!(events, requests, priorities, recorder, history) do
    %{initial: initial, frame: frame, delay: delay, horizon: horizon} = recorder
    {captures, contacts} = Enum.split_with(events, &Map.has_key?(priorities, &1["request_id"]))

    sources =
      for a <- captures do
        stop = a["ends_at_s"]

        {a["id"], a["starts_at_s"], stop, priorities[a["request_id"]], frame,
         if(delay, do: stop + delay, else: :null)}
      end

    sources =
      if initial > 0,
        do: [{:null, :null, :null, :null, initial, :null} | sources],
        else: sources

    service = for a <- contacts, do: {a, rate(requests[a["request_id"]]), 0}

    {products, unmatched} =
      Enum.map_reduce(sources, {service, history["slices"]}, fn {source, t, u, p, bits, due},
                                                                {sessions, slices} ->
        {rem, timely, completion, sessions, slices} =
          match_service({source, u}, bits, due, sessions, slices, 0)

        reason =
          cond do
            source == :null -> "undated_preload"
            rem > 0 -> "backlog_at_horizon"
            true -> :null
          end

        row = %{
          "activity_id" => source,
          "starts_at_s" => t,
          "capture_end_s" => u,
          "priority" => p,
          "volume_bit" => bits,
          "remaining_bit" => rem,
          "delivered_bit" => bits - rem,
          "deadline_s" => due,
          "completion_s" => completion,
          "on_time_bit" => timely,
          "reason" => reason,
          "late_bit" => if(is_number(due) and due <= horizon, do: bits - timely, else: 0),
          "censored_pending_bit" => if(is_number(due) and horizon < due, do: rem, else: 0),
          "latency_s" => if(reason == :null, do: completion - u, else: :null),
          "lateness_s" =>
            if(is_number(due) and is_number(completion),
              do: max(0, completion - due),
              else: :null
            )
        }

        {row, {sessions, slices}}
      end)

    check!("delivery_trace", unmatched == {[], []})
    check!("delivery_products", history["products"] == products)

    products
  end

  defp check_totals!(products, history) do
    by_priority =
      products
      |> Enum.reject(&(&1["priority"] == :null))
      |> Enum.group_by(&to_string(&1["priority"]))
      |> Map.new(fn {k, rows} -> {k, totals(rows)} end)

    summary = totals(products)

    check!(
      "delivery_totals",
      history["totals"] == summary and history["by_priority"] == by_priority
    )

    summary
  end

  defp rate(q) do
    mode = q["parameters"]["transmission"]
    hd(mode["symbol_rates_sps"]) * mode["net_bits_per_symbol"]
  end

  # Walk sessions in order, carrying the bit offset of a partially consumed clock.
  defp match_service(_, bits, _, [], slices, timely), do: {bits, timely, :null, [], slices}

  defp match_service(
         {id, captured} = source,
         bits,
         due,
         [{a, rate, offset} | tail],
         slices,
         timely
       ) do
    t = a["starts_at_s"]
    available = (a["ends_at_s"] - t) * rate - offset
    amount = min(bits, available)
    u = t + (offset + amount) / rate

    expected = %{
      "source_activity_id" => id,
      "session_id" => a["id"],
      "starts_at_s" => t + offset / rate,
      "ends_at_s" => u,
      "volume_bit" => amount
    }

    check!("delivery_trace", slices != [])

    check!(
      "delivery_before_capture",
      captured == :null or
        (is_number(hd(slices)["starts_at_s"]) and hd(slices)["starts_at_s"] >= captured and
           expected["starts_at_s"] >= captured)
    )

    check!("delivery_trace", hd(slices) == expected)

    timely =
      if is_number(due), do: timely + max(0, min(amount, (due - t) * rate - offset)), else: timely

    rest = if available > amount, do: [{a, rate, offset + amount} | tail], else: tail

    if amount == bits,
      do: {0, timely, u, rest, tl(slices)},
      else: match_service(source, bits - amount, due, rest, tl(slices), timely)
  end

  defp totals(rows) do
    fields = ~w(volume_bit remaining_bit delivered_bit late_bit censored_pending_bit)
    totals = Map.new(fields, fn key -> {key, Enum.sum_by(rows, & &1[key])} end)
    times = for row <- rows, is_number(row["latency_s"]), do: row["latency_s"]
    Map.put(totals, "max_latency_s", Enum.max(times, fn -> :null end))
  end
end
