defmodule Orbital.MissionVerification.PlanValidation.Battery do
  @moduledoc "Bus-side conservation over declared generation intervals or saved solar observations."
  alias Orbital.MissionVerification.PlanValidation.Checker, as: C

  def known?(%{"kind" => "constant", "power_w" => w}), do: is_number(w) and w >= 0

  def known?(%{"kind" => "piecewise_constant", "intervals" => xs})
      when is_list(xs) and length(xs) in 1..1000 do
    Enum.all?(xs, fn x ->
      is_number(x["starts_at_s"]) and is_number(x["ends_at_s"]) and
        x["starts_at_s"] < x["ends_at_s"] and is_number(x["power_w"]) and x["power_w"] >= 0
    end) and
      Enum.all?(Enum.chunk_every(xs, 2, 1, :discard), fn [a, b] ->
        a["ends_at_s"] <= b["starts_at_s"]
      end)
  end

  def known?(%{"kind" => "solar_array", "panels" => [_ | _], "bus_efficiency" => e}),
    do: is_number(e) and e > 0 and e <= 1

  def known?(_), do: false

  def split(%{"kind" => "piecewise_constant", "intervals" => xs}, segments) do
    split =
      for s <- segments,
          x <- xs,
          a = max(s.a, x["starts_at_s"]),
          b = min(s.b, x["ends_at_s"]),
          a < b,
          do: Map.put(%{s | a: a, b: b}, :generation, x["power_w"])

    if split != [] and hd(split).a == hd(segments).a and
         List.last(split).b == List.last(segments).b and
         Enum.all?(Enum.chunk_every(split, 2, 1, :discard), fn [x, y] -> x.b == y.a end),
       do: {:ok, split},
       else: {:unsupported, "unknown generation in declared interval gap"}
  end

  def split(_, segments), do: {:ok, segments}

  def integrate(c, segments) do
    Enum.reduce(segments, initial(c), fn s, state ->
      {next, _, _} =
        step(state, c, Map.get(s, :generation, c["generation"]["power_w"]) - s.load, s.b - s.a)

      next
    end)
  end

  # The network checker independently reconstructs and checks every heater
  # watt. Project the electrical evidence onto the ordinary battery checker.
  def paired(model) do
    levels =
      for l <- model["levels"] do
        samples =
          for row <- l["samples"] do
            %{
              row
              | "metrics" => row["metrics"]["battery"],
                "checks" => Enum.filter(row["checks"], &String.starts_with?(&1["id"], "battery_"))
            }
            |> Map.put(:heater, row["metrics"]["heater_load_w"])
          end

        %{
          l
          | "samples" => samples,
            "minimum_margins" =>
              Map.filter(l["minimum_margins"], fn {k, _} -> String.starts_with?(k, "battery_") end)
        }
      end

    %{model | "assumptions" => model["assumptions"]["battery"], "levels" => levels}
    |> Map.put(:paired, true)
  end

  def verify(%{"generation" => %{"structure" => _}}, _, _, _, path),
    do:
      {[
         C.issue(
           "battery_model_unsupported",
           path,
           "Structural solar shading is unsupported",
           "unsupported"
         )
       ], %{}}

  def verify(%{"storage" => "equivalent_circuit"} = c, segments, model, steps, path),
    do: Orbital.MissionVerification.PlanValidation.Circuit.verify(c, segments, model, steps, path)

  def verify(c, segments, model, steps, path) do
    solar = c["generation"]["kind"] == "solar_array"
    analytic = unless solar or is_map_key(model, :paired), do: integrate(c, segments)
    levels = model["levels"]
    ratings = get_in(model, ["assumptions", "generation_assumptions", "panel_ratings"])

    issues =
      C.check(
        Enum.sort(Enum.map(levels, & &1["sample_step_s"])) == Enum.sort(steps) and levels != [],
        "battery_coverage",
        path,
        "every configured battery cadence is required"
      )

    config =
      Map.take(
        c,
        ~w(initial_wh capacity_wh reserve_wh charge_efficiency discharge_efficiency max_charge_bus_w max_discharge_bus_w generation phase_load_w)
      )

    issues =
      issues ++
        C.check(
          Map.take(
            model["assumptions"],
            Map.keys(config) ++ ~w(max_charge_bus_w max_discharge_bus_w)
          ) == config and
            model["assumptions"]["model"] ==
              if(Map.take(config, ~w(max_charge_bus_w max_discharge_bus_w)) == %{},
                do: "ideal_energy_balance_v1",
                else: "rate_limited_energy_balance_v2"
              ) and model["status"] == "supported",
          "battery_configuration",
          path,
          "battery assumptions differ from inputs"
        )

    if solar and (not is_list(ratings) or levels == []) do
      throw({:unsupported_solar, path})
    end

    {ratings, issues} =
      if solar do
        rebuilt = Orbital.MissionVerification.PlanValidation.SolarRating.derive(c["generation"])
        valid = Orbital.MissionVerification.PlanValidation.Hardware.equal?(ratings, rebuilt)

        {rebuilt,
         C.check(
           valid,
           "battery_solar_rating",
           path,
           "panel rating differs from hardware and operating conditions"
         ) ++ issues}
      else
        {nil, issues}
      end

    {expected, issues} =
      Enum.reduce(
        Enum.sort_by(levels, & &1["sample_step_s"], :desc),
        {analytic, issues},
        fn level, {_, issues} ->
          {sampled, errors} = samples(level, c, segments, ratings, path)
          predicted = analytic || sampled

          errors =
            errors ++
              C.check(
                predicted["minimum_energy_wh"] + 1.0e-8 >= c["reserve_wh"],
                "battery_reserve",
                path,
                "energy below reserve"
              ) ++
              C.check(predicted["unserved_wh"] <= 1.0e-8, "battery_supply", path, "unmet demand") ++
              C.check(
                state?(level["initial_state"], initial(c)),
                "battery_initial_state",
                path,
                "incorrect initial balance"
              ) ++
              C.check(
                state?(level["final_state"], predicted),
                "battery_final_state",
                path,
                "incorrect final balance"
              ) ++
              C.check(
                C.near?(
                  get_in(level, ["state_extrema", "energy_wh", "min"]),
                  predicted["minimum_energy_wh"]
                ),
                "battery_minimum_energy",
                path,
                "incorrect minimum stored energy"
              )

          {predicted, errors ++ issues}
        end
      )

    {issues,
     Map.put(expected, "generation_basis", if(solar, do: "saved_evidence", else: "declared"))}
  catch
    {:unsupported_solar, location} ->
      {[
         C.issue(
           "battery_model_unsupported",
           location,
           "saved solar ratings and samples required",
           "unsupported"
         )
       ], %{}}
  end

  defp state?(got, want),
    do: Enum.all?(~w(energy_wh unserved_wh curtailed_wh), &C.near?(got[&1], want[&1]))

  defp samples(level, c, segments, ratings, path) do
    first = hd(segments).a
    stop = List.last(segments).b

    panels = c["generation"]["panels"] || []

    checks =
      if Enum.any?(panels, &Map.has_key?(&1, "drive")) do
        C.check(
          Orbital.MissionVerification.PlanValidation.ArrayGeometry.continuous?(
            panels,
            Enum.drop(level["samples"], 1)
          ),
          "array_kinematics",
          path,
          "joint motion between adjacent midpoints exceeds rate or acceleration"
        )
      else
        []
      end

    {state, last, _, minima, errors} =
      Enum.reduce(level["samples"], {initial(c), first, segments, %{}, checks}, fn sample,
                                                                                   {state, last,
                                                                                    remaining,
                                                                                    minima,
                                                                                    errors} ->
        a = sample["starts_at_s"]
        b = sample["ends_at_s"]
        zero = minima == %{}
        rest = Enum.drop_while(remaining, &(&1.b <= a))
        s = List.first(rest)

        valid =
          is_number(a) and is_number(b) and a == last and if(zero, do: b == first, else: b > a) and
            s != nil and s.a <= a and b <= s.b and sample["epoch_s"] == b and
            sample["evaluated_at_s"] == a + (b - a) / 2 and
            b - a <= level["sample_step_s"] + 1.0e-7

        if valid do
          metrics = sample["metrics"]
          s = if is_map_key(sample, :heater), do: %{s | load: s.load + sample.heater}, else: s

          {generation, ok} =
            cond do
              zero ->
                {s.load, metrics == %{}}

              c["generation"]["kind"] == "solar_array" ->
                solar(
                  c["generation"],
                  ratings,
                  metrics["generation_evidence"],
                  s,
                  sample["evaluated_at_s"]
                )

              true ->
                {Map.get(s, :generation, c["generation"]["power_w"]),
                 metrics["generation_evidence"] == %{"model" => "declared_bus_power"}}
            end

          {next, power, checks} = step(state, c, generation - s.load, b - a)

          good =
            ok and
              (zero or
                 (C.near?(metrics["load_w"], s.load) and
                    C.near?(metrics["generation_w"], generation) and
                    C.near?(metrics["battery_power_w"], power) and
                    metrics["reserve_crossing_offset_s"] == :null))

          es =
            C.check(
              sample["phase"] == s.phase and sample["mode"] == s.evidence_mode and
                sample["scope"] == s.scope,
              "battery_interval_binding",
              path,
              "phase or mode differs from timeline"
            ) ++
              C.check(
                good,
                "battery_metrics",
                path,
                "inconsistent generation, load or storage power"
              ) ++
              C.check(
                state?(sample["state"], next),
                "battery_sample_state",
                path,
                "incorrect interval balance"
              ) ++
              C.check(
                checks?(sample["checks"], checks),
                "battery_checks",
                path,
                "incorrect battery margin, unit or status"
              )

          {next, b, rest, Map.merge(minima, checks, fn _, x, y -> min(x, y) end), es ++ errors}
        else
          {state, last, remaining, minima,
           [C.issue("battery_coverage", path, "invalid battery interval") | errors]}
        end
      end)

    errors =
      errors ++
        C.check(
          last == stop and level["evaluated_through_s"] == stop and
            level["uncovered_intervals"] == [],
          "battery_coverage",
          path,
          "incomplete battery history"
        ) ++
        C.check(
          level["status"] == "supported" and level["first_issue"] == :null and
            map_size(level["minimum_margins"]) == map_size(minima) and
            Enum.all?(minima, fn {k, v} -> margin?(level["minimum_margins"][k], k, v) end),
          "battery_minimum_margin",
          path,
          "incorrect minimum margin or status"
        )

    {state, errors}
  end

  defp checks?(rows, expected) do
    length(rows) == map_size(expected) and
      Enum.zip_with(rows |> Enum.sort_by(& &1["id"]), Enum.sort(expected), fn row, {id, v} ->
        row["id"] == id and row["status"] == "supported" and v >= -1.0e-8 and margin?(row, id, v)
      end)
      |> Enum.all?()
  end

  defp margin?(row, id, v),
    do:
      C.near?(row["margin"], v) and
        row["margin_unit"] == if(id == "battery_discharge_power", do: "W", else: "Wh")

  defp initial(c),
    do: %{
      "energy_wh" => c["initial_wh"],
      "minimum_energy_wh" => c["initial_wh"],
      "unserved_wh" => 0.0,
      "curtailed_wh" => 0.0,
      "charge_limited_wh" => 0.0
    }

  defp step(s, c, net, dt) do
    hours = dt / 3600
    surplus = max(net, 0)
    demand = max(-net, 0)
    charge = min(surplus, Map.get(c, "max_charge_bus_w", surplus))
    discharge = min(demand, Map.get(c, "max_discharge_bus_w", demand))
    power = charge * c["charge_efficiency"] - discharge / c["discharge_efficiency"]
    start = s["energy_wh"]
    raw = start + power * hours
    energy = max(0, min(c["capacity_wh"], raw))
    accepted = min(charge * hours, (c["capacity_wh"] - start) / c["charge_efficiency"])
    supplied = min(discharge * hours, start * c["discharge_efficiency"])

    next = %{
      "energy_wh" => energy,
      "minimum_energy_wh" => min(s["minimum_energy_wh"], energy),
      "unserved_wh" => s["unserved_wh"] + (demand * hours - supplied),
      "curtailed_wh" => s["curtailed_wh"] + (surplus * hours - accepted),
      "charge_limited_wh" => s["charge_limited_wh"] + (surplus - charge) * hours
    }

    checks = %{
      "battery_reserve" => min(start, energy) - c["reserve_wh"],
      "battery_energy_supply" => min(start, raw)
    }

    checks =
      if dt > 0 and is_number(c["max_discharge_bus_w"]),
        do: Map.put(checks, "battery_discharge_power", c["max_discharge_bus_w"] - demand),
        else: checks

    {next, power, checks}
  end

  @doc false
  def solar(g, ratings, e, segment, t) do
    driven = Enum.any?(g["panels"], &Map.has_key?(&1, "drive"))

    pose =
      if driven, do: Orbital.MissionVerification.PlanValidation.ResourceTimeline.pose(segment, t)

    f = e["visible_fraction"]
    limit = g["max_array_input_w"]
    flux = g["solar_irradiance_w_m2"] || get_in(g, ["irradiance", "solar_irradiance_w_m2"])

    flux =
      if driven and get_in(g, ["irradiance", "kind"]) == "inverse_square" do
        ratio = g["irradiance"]["reference_distance_km"] / e["solar_range_km"]
        g["irradiance"]["reference_irradiance_w_m2"] * ratio * ratio
      else
        flux
      end

    ok =
      is_number(f) and f >= 0 and f <= 1 and e["spacecraft_sunlit"] == f > 0 and
        e["shadow_model"] == g["shadow_model"] and
        case e["occultation_regime"] do
          "umbra" ->
            f == 0

          "none" ->
            f == 1

          r when r in ["penumbra", "antumbra"] ->
            g["shadow_model"] == "finite_sun" and f > 0 and f < 1

          _ ->
            false
        end and length(g["panels"]) == length(e["panels"]) and
        length(ratings) == length(g["panels"])

    {total, ok} =
      Enum.zip([g["panels"], ratings, e["panels"]])
      |> Enum.reduce({0, ok}, fn {p, r, obs}, {sum, ok} ->
        cosine = obs["incidence_cosine"]
        incident = obs["unshadowed_incident_w"]

        w =
          if p["area_m2"] == 0,
            do: 0,
            else: f * incident * (r["effective_area_m2"] / p["area_m2"])

        expected = if limit, do: obs["array_terminal_w"], else: obs["generation_w"]

        ok =
          ok and
            (is_nil(p["drive"]) or
               Orbital.MissionVerification.PlanValidation.ArrayGeometry.check(p, obs, e, pose)) and
            p["id"] == obs["id"] and p["id"] == r["id"] and cosine >= -1 and cosine <= 1 and
            is_number(incident) and incident >= 0 and
            ((cosine > 0 and p["area_m2"] > 0) or incident == 0) and
            (is_nil(flux) or C.near?(incident, flux * max(0, cosine) * p["area_m2"])) and
            C.near?(expected, if(limit, do: w, else: w * g["bus_efficiency"]))

        {sum + w, ok}
      end)

    bus = min(total, limit || total) * g["bus_efficiency"]

    variant =
      cond do
        driven -> "articulated_solar_array_v1"
        limit -> "conditioned_solar_array_v2"
        true -> "body_fixed_solar_array_v1"
      end

    ok = ok and e["model"] == variant

    ok =
      if limit do
        ok and
          C.near?(e["array_terminal_w"], total) and
          C.near?(e["array_clipped_w"], max(0, total - limit)) and C.near?(e["bus_w"], bus)
      else
        ok
      end

    {bus, ok}
  end
end
