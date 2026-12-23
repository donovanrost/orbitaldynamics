defmodule Orbital.MissionVerification.PlanValidation.Budget do
  @moduledoc """
  Independent study-budget checks. Reconstructs the written and delivered
  bit-index intervals from verified samples and intersects them to recover FIFO
  delays and attribution. No reference, recorder or link producer is called.
  """
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionVerification.PlanValidation.DataStorage

  def verify(inputs, report, budget) do
    inputs = Orbital.MissionVerification.PlanValidation.Contacts.resource_inputs(inputs)
    study = DataStorage.with_operations!(inputs["study"])
    {issues, assets} = DataStorage.check(inputs, report, "data_budget")
    require!(issues == [], "independent recorder replay failed")

    require!(
      Enum.sort(Map.keys(assets)) == Enum.sort(Map.keys(budget["assets"])),
      "spacecraft mismatch"
    )

    require!(
      budget["id"] == "data_budget:" <> Encoding.content_digest(Map.delete(budget, "id")),
      "budget identity mismatch"
    )

    require!(
      budget["schema_contract"] == "data_budget.v1" and budget["playback"] == "fifo" and
        budget["overflow"] == "reject_incoming" and
        budget["delivery"] == "end_of_transmission" and budget["fleet"]["coverage"] == "supported",
      "budget model or coverage mismatch"
    )

    require!(
      Map.keys(assets) |> Enum.sort() == Enum.sort(Map.keys(budget["spacecraft"])),
      "unexpected spacecraft results"
    )

    all =
      Enum.flat_map(assets, fn {asset, recorders} ->
        [model_id] = Map.keys(recorders)
        models = report["attitude_planning"]["resource_feasibility"]["assets"][asset]["models"]
        model = Enum.find(models, &(&1["id"] == model_id))
        ledger = budget["assets"][asset]

        require!(
          ledger["trace_digest"] == Encoding.content_digest(model) and
            ledger["recorder_id"] == model_id and
            ledger["study_id"] == inputs["study"]["study_id"] and
            ledger["time_system"] == report["time_system"],
          "trace binding mismatch"
        )

        result = budget["spacecraft"][asset]
        level = Enum.min_by(model["levels"], & &1["sample_step_s"])
        authored = Enum.find(study["resources"]["assets"][asset], &(&1["id"] == model_id))
        cfg = authored["configuration"]

        require!(
          Enum.all?(cfg, fn {key, value} -> model["assumptions"][key] == value end),
          "recorder assumptions differ from authored configuration"
        )

        initial = level["initial_state"]["stored_bit"]

        require!(
          ledger["initial_lots"] == [%{"volume_bit" => initial, "generated_at_s" => :null}] and
            ledger["coverage"] == "supported" and
            ledger["sample_step_s"] == level["sample_step_s"] and
            Enum.all?(~w(capacity_bit max_read_bit_s max_write_bit_s), &(ledger[&1] == cfg[&1])),
          "recorder input mismatch"
        )

        ops = get_in(inputs, ["study", "data_storage_operations", asset]) || %{}

        require!(
          ops["allocated_passes"] == ledger["allocated_passes"],
          "allocated pass binding mismatch"
        )

        expected_contacts =
          if ops["allocated_passes"] do
            for c <- ops["allocated_passes"]["contacts"], into: %{} do
              pass = c["downlink_pass_capacity"]
              {pass["contact_binding"]["contact_id"], {"pass_capacity", pass["id"]}}
            end
          else
            Map.new(cfg["downlink_contacts"] || [], &{&1["contact_id"], {"declared_rate", :null}})
          end

        activities =
          Enum.filter(report["activities"], &(&1["asset_id"] == asset))
          |> Enum.group_by(& &1["request_id"])

        samples =
          level["samples"]
          |> Enum.map(fn sample ->
            {kind, id} =
              case sample["scope"] do
                "activity:" <> request ->
                  [a] =
                    Enum.filter(
                      Map.fetch!(activities, request),
                      &(&1["starts_at_s"] <= sample["starts_at_s"] and
                          sample["ends_at_s"] <= &1["ends_at_s"])
                    )

                  {"product", a["id"]}

                scope ->
                  {"continuous", scope}
              end

            sample = Map.merge(sample, %{"scope" => id, "source_kind" => kind})
            # Replay has already checked the mode, available bits and read
            # limit. Reconstruct the contact that actually had the port.
            if sample["ends_at_s"] > sample["starts_at_s"] and
                 Map.has_key?(sample["metrics"], "delivered_bit") do
              rate = sample["mode"]["parameters"]["delivery_rate_bit_s"]

              update_in(sample, ["metrics"], fn m ->
                Map.merge(m, %{
                  "contact_id" => "delivery:" <> id,
                  "offered_rate_bit_s" => rate,
                  "mode_tx_cap_bit_s" => rate,
                  "downlink_rate_bit_s" => rate,
                  "downlinked_bit" => m["delivered_bit"],
                  "unused_downlink_bit" => 0
                })
              end)
            else
              sample
            end
          end)
          |> Enum.with_index()

        deliveries =
          for {s, _} <- samples,
              s["ends_at_s"] > s["starts_at_s"],
              Map.has_key?(s["metrics"], "delivered_bit"),
              into: %{},
              do: {s["metrics"]["contact_id"], {"declared_rate", :null}}

        require!(
          not Enum.any?(Map.keys(deliveries), &Map.has_key?(expected_contacts, &1)),
          "ambiguous playback contact"
        )

        expected_contacts = Map.merge(expected_contacts, deliveries)

        require!(
          length(ledger["contacts"]) == map_size(expected_contacts),
          "duplicate playback contact"
        )

        require!(
          Map.new(
            ledger["contacts"],
            &{&1["contact_id"], {&1["capacity_kind"], &1["capacity_id"]}}
          ) == expected_contacts,
          "contact capacity provenance mismatch"
        )

        require!(
          ledger["starts_at_s"] == hd(level["samples"])["starts_at_s"] and
            ledger["ends_at_s"] == level["evaluated_through_s"],
          "horizon mismatch"
        )

        rows =
          Enum.flat_map(samples, fn {s, i} ->
            m = s["metrics"]
            dt = s["ends_at_s"] - s["starts_at_s"]

            common = %{
              "evidence" => "samples/#{i}",
              "timing" => "interval",
              "starts_at_s" => s["starts_at_s"],
              "ends_at_s" => s["ends_at_s"]
            }

            for kind <- ["offer", "generation"],
                dt > 0,
                (kind == "generation" and m["generated_bit"] > 0) or
                  (kind == "offer" and is_binary(m["contact_id"])) do
              if kind == "generation",
                do:
                  Map.merge(common, %{
                    "kind" => kind,
                    "amount" => m["generated_bit"] / dt,
                    "source_kind" => s["source_kind"],
                    "source_id" => s["scope"]
                  }),
                else:
                  Map.merge(common, %{
                    "kind" => kind,
                    "amount" => m["offered_rate_bit_s"],
                    "contact_id" => m["contact_id"],
                    "playback_cap" => m["mode_tx_cap_bit_s"]
                  })
            end
          end)

        require!(rows == ledger["ledger"], "ledger differs from saved samples")
        final = level["final_state"]
        totals = result["totals"]

        for {key, expected} <- [
              {"initial_bit", initial},
              {"generated_bit", final["generated_bit"]},
              {"delivered_bit", final["downlinked_bit"] + Map.get(final, "delivered_bit", 0)},
              {"backlog_bit", final["stored_bit"]},
              {"overflow_bit", Enum.sum(for {s, _} <- samples, do: s["metrics"]["overflow_bit"])},
              {"write_rejected_bit",
               Enum.sum(for {s, _} <- samples, do: s["metrics"]["write_rate_excess_bit"])}
            ],
            do: close!(totals[key], expected)

        pieces = curves(samples, cfg, initial)
        check_matches!(pieces, result)
        check_products!(samples, pieces, result)

        for {id, c} <- result["contacts"] do
          require!(
            expected_contacts[id] == {c["capacity_kind"], c["capacity_id"]},
            "reported contact identity mismatch"
          )

          contact_samples = for {s, _} <- samples, s["metrics"]["contact_id"] == id, do: s

          offered =
            Enum.sum(
              for s <- contact_samples,
                  do: s["metrics"]["offered_rate_bit_s"] * (s["ends_at_s"] - s["starts_at_s"])
            )

          empty = Enum.sum(for s <- contact_samples, do: s["metrics"]["unused_downlink_bit"])
          delivered = Enum.sum(for s <- contact_samples, do: s["metrics"]["downlinked_bit"])
          close!(c["offered_bit"], offered)
          close!(c["store_empty_bit"], empty)
          close!(c["delivered_bit"], delivered)
          close!(c["rate_limited_bit"], offered - empty - delivered)
        end

        require!(
          Enum.sort(Map.keys(expected_contacts)) == Enum.sort(Map.keys(result["contacts"])),
          "contact coverage mismatch"
        )

        peak =
          Enum.reduce(samples, initial, fn {s, _}, acc -> max(acc, s["state"]["stored_bit"]) end)

        close!(result["peak_bit"], peak)
        close!(result["min_margin_bit"], cfg["capacity_bit"] - peak)
        known = for {a, b, w, _, _, _} <- pieces, is_number(a), do: {a, b, w}
        check_latency!(known, result["latency"])
        known
      end)

    spacecraft = Map.values(budget["spacecraft"])

    for key <-
          ~w(initial_bit generated_bit delivered_bit overflow_bit write_rejected_bit backlog_bit) do
      close!(
        budget["fleet"]["covered_totals"][key],
        Enum.sum(for r <- spacecraft, do: r["totals"][key])
      )
    end

    close!(
      budget["fleet"]["censored_delivered_bit"],
      Enum.sum(for r <- spacecraft, do: r["censored_delivered_bit"])
    )

    check_latency!(all, budget["fleet"]["latency"])
    :ok
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp curves(samples, cfg, initial) do
    origin = elem(hd(samples), 0)["starts_at_s"]
    writes = if initial > 0, do: [{0, initial, :null, :null, "initial"}], else: []

    {_, _, _, writes, reads} =
      Enum.reduce(samples, {initial, initial, 0, writes, []}, fn {s, _}, {stored, w, d, ws, ds} ->
        dt = s["ends_at_s"] - s["starts_at_s"]

        if dt == 0 do
          {stored, w, d, ws, ds}
        else
          m = s["metrics"]
          input = min(cfg["max_write_bit_s"], m["generated_bit"] / dt)
          output = m["downlink_rate_bit_s"]
          # Independently invert the net unconstrained slope to find the change in service.
          delta = input - output

          crossing =
            cond do
              delta > 0 -> (cfg["capacity_bit"] - stored) / delta
              delta < 0 -> -stored / delta
              true -> dt
            end

          t1 = max(0, min(dt, crossing))

          {w, d, ws, ds, _} =
            Enum.reduce(
              [{t1, input, output}, {dt - t1, min(input, output), min(input, output)}],
              {w, d, ws, ds, s["starts_at_s"] - origin},
              fn {duration, g, r}, {w, d, ws, ds, a} ->
                b = a + duration

                ws =
                  if g * duration > 0,
                    do: [{w, w + g * duration, a, b, s["scope"]} | ws],
                    else: ws

                ds =
                  if r * duration > 0,
                    do: [{d, d + r * duration, a, b, m["contact_id"]} | ds],
                    else: ds

                {w + g * duration, d + r * duration, ws, ds, b}
              end
            )

          {s["state"]["stored_bit"], w, d, ws, ds}
        end
      end)

    intersections(Enum.reverse(writes), Enum.reverse(reads), [])
    |> Enum.map(fn {a, b, m, s, c, t} -> {a, b, m, s, c, origin + t} end)
  end

  defp intersections([], _, acc), do: acc
  defp intersections(_, [], acc), do: acc

  defp intersections([w | ws] = writes, [d | ds] = reads, acc) do
    {w0, w1, _, _, source} = w
    {d0, d1, _, _, contact} = d
    left = max(w0, d0)
    right = min(w1, d1)

    acc =
      if right > left do
        age = fn x ->
          if source == "initial", do: :null, else: max(0, inverse(d, x) - inverse(w, x))
        end

        [{age.(left), age.(right), right - left, source, contact, inverse(d, right)} | acc]
      else
        acc
      end

    intersections(if(w1 <= d1, do: ws, else: writes), if(d1 <= w1, do: ds, else: reads), acc)
  end

  defp inverse({left, right, a, b, _}, x), do: a + (b - a) * ((x - left) / (right - left))

  defp check_matches!(pieces, r) do
    expected =
      Enum.reduce(pieces, %{}, fn {_, _, mass, source, contact, _}, m ->
        Map.update(m, {source, contact}, mass, &(&1 + mass))
      end)

    rows =
      for {contact, c} <- r["contacts"],
          {source, mass} <- c["by_source_bit"],
          into: %{},
          do: {{source, contact}, mass}

    require!(
      MapSet.new(Map.keys(rows)) == MapSet.new(Map.keys(expected)),
      "FIFO attribution keys differ"
    )

    Enum.each(expected, fn {{s, c}, mass} ->
      close!(rows[{s, c}], mass)
      if s != "initial", do: close!(r["sources"][s]["by_contact_bit"][c], mass)
    end)

    close!(r["censored_delivered_bit"], Enum.sum(for {:null, _, m, _, _, _} <- pieces, do: m))
  end

  defp check_products!(samples, pieces, result) do
    sources =
      samples
      |> Enum.map(&elem(&1, 0))
      |> Enum.filter(&(&1["metrics"]["generated_bit"] > 0))
      |> Enum.group_by(& &1["scope"])

    require!(
      Enum.sort(Map.keys(sources)) == Enum.sort(Map.keys(result["sources"])),
      "source coverage mismatch"
    )

    for {id, rows} <- sources do
      src = result["sources"][id]

      for {key, metric} <- [
            {"generated_bit", "generated_bit"},
            {"overflow_bit", "overflow_bit"},
            {"write_rejected_bit", "write_rate_excess_bit"}
          ] do
        close!(src[key], Enum.sum(for r <- rows, do: r["metrics"][metric]))
      end

      delivered = for {_, _, mass, ^id, c, epoch} <- pieces, do: {c, mass, epoch}
      by_contact = Enum.group_by(delivered, &elem(&1, 0), &elem(&1, 1))

      require!(
        Enum.sort(Map.keys(by_contact)) == Enum.sort(Map.keys(src["by_contact_bit"])),
        "source contact attribution mismatch"
      )

      mass = Enum.sum(for {_, v, _} <- delivered, do: v)
      close!(src["delivered_bit"], mass)

      close!(
        src["backlog_bit"],
        src["generated_bit"] - src["overflow_bit"] - src["write_rejected_bit"] - mass
      )

      last = Enum.max(for r <- rows, do: r["ends_at_s"])
      close!(src["end_s"], last)

      require!(src["source_kind"] == hd(rows)["source_kind"], "source classification mismatch")

      cond do
        src["source_kind"] == "continuous" ->
          require!(
            src["completion_s"] == :null and src["product_latency_s"] == :null and
              src["incomplete_reason"] == :null,
            "continuous source has product metadata"
          )

        is_number(src["completion_s"]) ->
          close!(src["backlog_bit"], 0)
          close!(src["write_rejected_bit"] + src["overflow_bit"], 0)
          completion = Enum.max(for {_, _, t} <- delivered, do: t)
          close!(src["completion_s"], completion)
          close!(src["product_latency_s"], max(0, completion - last))
          require!(src["incomplete_reason"] == :null, "complete source has an incomplete reason")

        true ->
          reason =
            if src["write_rejected_bit"] + src["overflow_bit"] > 0,
              do: "lost",
              else: "backlog_at_horizon"

          require!(
            src["incomplete_reason"] == reason and src["product_latency_s"] == :null and
              (src["backlog_bit"] > 0 or reason == "lost"),
            "source completion mismatch"
          )
      end
    end
  end

  defp check_latency!([], summary), do: close!(summary["known_bit"], 0)

  defp check_latency!(pieces, summary) do
    mass = Enum.sum(for {_, _, w} <- pieces, do: w)
    low = Enum.min(for {a, b, _} <- pieces, do: min(a, b))
    high = Enum.max(for {a, b, _} <- pieces, do: max(a, b))
    close!(summary["min_s"], low)
    close!(summary["max_s"], high)
    close!(summary["known_bit"], mass)
    close!(summary["mean_s"], Enum.sum(for {a, b, w} <- pieces, do: (a + b) * w / 2) / mass)

    for {key, p} <- [{"p50_s", 0.5}, {"p90_s", 0.9}, {"p99_s", 0.99}] do
      {_, q} =
        Enum.reduce(1..60, {low, high}, fn _, {l, h} ->
          x = l + (h - l) / 2

          below =
            Enum.sum(
              for {a, b, w} <- pieces do
                cond do
                  x >= max(a, b) -> w
                  x <= min(a, b) -> 0
                  true -> w * (x - min(a, b)) / abs(b - a)
                end
              end
            )

          if below >= mass * p, do: {l, x}, else: {x, h}
        end)

      close!(summary[key], q)
    end
  end

  defp close!(value, expected),
    do:
      require!(
        is_number(value) and abs(value - expected) <= 1.0e-7 + 1.0e-9 * abs(expected),
        "budget value #{inspect(value)} disagrees with independent value #{inspect(expected)}"
      )

  defp require!(true, _), do: :ok
  defp require!(_, msg), do: raise(ArgumentError, msg)
end
