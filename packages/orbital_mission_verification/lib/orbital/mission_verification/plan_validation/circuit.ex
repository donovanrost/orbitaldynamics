defmodule Orbital.MissionVerification.PlanValidation.Circuit do
  @moduledoc """
  Independent continuous-time circuit check. Reconstructs cell parameters from
  the study and integrates the regulated current at every RK4 stage.
  """
  alias Orbital.MissionVerification.PlanValidation.{Battery, Checker, SolarRating}
  @keys ~w(soc polarization_v throughput_ah curtailed_wh heat_j)

  def verify(c, segments, model, steps, path) do
    levels = model["levels"]
    panels = c["generation"]["panels"] || []

    if match?(
         [%{"kind" => "battery_bus"} | _],
         get_in(c, ["generation", "electrical", "channels"])
       ) or is_map_key(model, :paired) or not is_number(c["temperature_k"]) or
         List.last(segments).b - hd(segments).a > 86400 or
         Enum.any?(panels, &Map.has_key?(&1, "drive")) or
         model["status"] != "supported" or levels == [] or
         Enum.any?(
           levels,
           &(&1["status"] != "supported" or not is_list(&1["samples"]) or &1["samples"] == [])
         ),
       do: throw(:unsupported_circuit)

    ratings = if panels != [], do: SolarRating.derive(c["generation"])

    check(
      Map.take(model["assumptions"], Map.keys(c)) == c and
        model["assumptions"]["model"] == "equivalent_circuit_v1" and
        Enum.sort(steps) == Enum.sort(Enum.map(levels, & &1["sample_step_s"]))
    )

    cell = prepare(c)

    predicted =
      for level <- levels do
        start = hd(segments).a
        initial = [c["initial_soc"], Map.get(c, "initial_polarization_v", 0), 0.0, 0.0, 0.0]
        check(close?(initial, level["initial_state"]))

        {last, _, state, _, minima} =
          Enum.reduce(level["samples"], {start, segments, initial, 0, %{}}, fn sample,
                                                                               {last, rest, state,
                                                                                work, minima} ->
            a = sample["starts_at_s"]
            b = sample["ends_at_s"]
            rest = Enum.drop_while(rest, &(&1.b <= a))
            s = hd(rest)
            dt = b - a

            check(
              a == last and s.a <= a and b <= s.b and dt <= level["sample_step_s"] + 1.0e-7 and
                if(work == 0, do: dt == 0, else: dt > 0) and sample["epoch_s"] == b and
                sample["evaluated_at_s"] == a + dt / 2 and
                sample["phase"] == s.phase and sample["scope"] == s.scope and
                sample["mode"] == s.evidence_mode
            )

            metrics = sample["metrics"]

            {g, ok} =
              cond do
                dt == 0 ->
                  {s.load, metrics == %{}}

                ratings ->
                  Battery.solar(
                    c["generation"],
                    ratings,
                    metrics["generation_evidence"],
                    s,
                    a + dt / 2
                  )

                true ->
                  {Map.get(s, :generation, c["generation"]["power_w"]),
                   metrics["generation_evidence"] == %{"model" => "declared_bus_power"}}
              end

            check(
              ok and
                (dt == 0 or
                   (Checker.near?(metrics["load_w"], s.load) and
                      Checker.near?(metrics["generation_w"], g)))
            )

            n = ceil(dt / cell.step)
            if work + n > 500_000, do: throw(:unsupported_circuit)
            next = if dt == 0, do: state, else: integrate(cell, state, g - s.load, dt)

            check(
              close?(next, sample["state"]) and
                hd(next) >= 1 - c["max_depth_of_discharge"] - 1.0e-4
            )

            if dt > 0 do
              check(Checker.near?(metrics["cell_temperature_k"], cell.t))
              {amps, volts} = terminal(cell, next, g - s.load)

              check(
                is_number(metrics["current_a"]) and is_number(metrics["terminal_v"]) and
                  abs(metrics["current_a"] - amps) <=
                    0.01 * cell.c["parallel"] + 0.001 * abs(amps) and
                  abs(metrics["terminal_v"] - volts) <= 0.003 * cell.c["series"]
              )

              check(
                is_number(metrics["heat_j"]) and
                  abs(metrics["heat_j"] - (List.last(next) - List.last(state))) <=
                    1 + 0.002 * abs(metrics["heat_j"])
              )
            end

            checks = sample["checks"]

            ids =
              ~w(battery_reserve battery_energy_supply) ++
                if(g < s.load,
                  do: ~w(battery_discharge_capability battery_discharge_temperature),
                  else: []
                )

            check(
              Enum.sort(Enum.map(checks, & &1["id"])) == Enum.sort(ids) and
                Enum.all?(
                  checks,
                  &(&1["status"] == "supported" and is_number(&1["margin"]) and &1["margin"] >= 0)
                )
            )

            units = %{
              "battery_energy_supply" => "Wh",
              "battery_reserve" => "1",
              "battery_discharge_temperature" => "K",
              "battery_discharge_capability" => "W"
            }

            minima =
              Enum.reduce(checks, minima, fn row, acc ->
                id = row["id"]
                value = row["margin"]
                check(row["margin_unit"] == units[id])

                case id do
                  "battery_reserve" ->
                    check(
                      abs(value - (min(hd(state), hd(next)) - 1 + c["max_depth_of_discharge"])) <=
                        1.0e-4
                    )

                  "battery_energy_supply" ->
                    check(value == 0)

                  "battery_discharge_temperature" ->
                    [lo, hi] = cell.b["discharge_window_k"]
                    check(Checker.near?(value, min(cell.t - lo, hi - cell.t)))

                  _ ->
                    :ok
                end

                Map.update(acc, id, %{"margin_unit" => units[id], "margin" => value}, fn old ->
                  %{old | "margin" => min(old["margin"], value)}
                end)
              end)

            {b, rest, next, work + 1 + n, minima}
          end)

        check(
          level["minimum_margins"] == minima and level["first_issue"] == :null and
            last == List.last(segments).b and level["evaluated_through_s"] == last and
            level["uncovered_intervals"] == [] and close?(state, level["final_state"])
        )

        Map.new(Enum.zip(@keys, state))
      end

    {[], List.last(predicted)}
  catch
    :unsupported_circuit ->
      {[
         Checker.issue(
           "battery_model_unsupported",
           path,
           "requires a bounded standalone circuit trace at fixed temperature",
           "unsupported"
         )
       ], %{}}

    :invalid_circuit ->
      {[
         Checker.issue(
           "battery_circuit",
           path,
           "circuit evidence disagrees with independent integration"
         )
       ], %{}}
  end

  defp check(true), do: :ok
  defp check(false), do: throw(:invalid_circuit)

  defp close?(values, state) do
    state["unserved_wh"] == 0 and
      Enum.zip([@keys, values, [1.0e-4, 0.002, 0.001, 0.005, 1.0]])
      |> Enum.all?(fn {key, x, tol} ->
        is_number(state[key]) and
          abs(state[key] - x) <=
            tol + 0.001 * abs(x) * if(key in ["heat_j", "curtailed_wh"], do: 1, else: 0)
      end)
  end

  defp factor(c, key, sign) do
    if u = c["usage"] do
      p = c["cell"]["ageing"]

      1 +
        sign *
          Enum.sum(
            for {kind, amount, temp, stress} <- [
                  {"calendar", "calendar_days", "calendar_k", "mean_soc"},
                  {"cycle", "throughput_ah", "cycle_k", "depth"}
                ] do
              k = p[key][kind]

              k["coefficient"] * :math.pow(u[amount] / p[amount], k["exponent"]) *
                :math.pow(u[stress], k["stress_exponent"]) *
                :math.exp(k["activation_k"] * (1 / p["reference_k"] - 1 / u[temp]))
            end
          )
    else
      1.0
    end
  end

  defp interpolate(axis, values, x) do
    [{a, y}, {b, w}] =
      Enum.zip(axis, values)
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.find(fn [{a, _}, {b, _}] -> a <= x and x <= b end)

    y + (w - y) * (x - a) / (b - a)
  end

  @doc false
  def prepare(c) do
    b = c["cell"]
    t = c["temperature_k"]
    axis = b["temperature_k"]

    unless is_number(t) and hd(axis) <= t and t <= List.last(axis),
      do: throw(:unsupported_circuit)

    check(
      is_integer(c["series"]) and is_integer(c["parallel"]) and
        Enum.all?(~w(charge_converter_efficiency discharge_converter_efficiency), fn k ->
          is_number(c[k]) and c[k] > 0 and c[k] <= 1
        end)
    )

    check(
      hd(b["soc"]) == 0 and List.last(b["soc"]) == 1 and
        Enum.all?([axis, b["soc"]], fn xs ->
          length(xs) in 2..128 and
            Enum.all?(Enum.chunk_every(xs, 2, 1, :discard), fn [a, b] ->
              is_number(a) and is_number(b) and a < b
            end)
        end)
    )

    check(
      Enum.all?([b["charge_ohm"], b["discharge_ohm"]], fn rows ->
        length(rows) == length(axis) and
          Enum.all?(rows, fn row ->
            length(row) == length(b["soc"]) and Enum.all?(row, &(is_number(&1) and &1 > 0))
          end)
      end)
    )

    check(length(b["ocv_v"]) == length(b["soc"]) and length(b["entropy_v_k"]) == length(b["soc"]))
    growth = factor(c, "resistance", 1)
    resistance = fn rows -> Enum.zip_with(rows, &(growth * interpolate(axis, &1, t))) end
    r = if b["rc"], do: interpolate(axis, b["rc"]["resistance_ohm"], t) * growth, else: 0.0
    cap = b["rc"]["capacitance_f"]
    ch = resistance.(b["charge_ohm"])
    dis = resistance.(b["discharge_ohm"])
    min_r = Enum.min(ch ++ dis)
    step = if r > 0, do: min(0.5, 0.1 * cap * r * min_r / (r + min_r)), else: 0.5

    check(
      b["capacity_ah"] > 0 and factor(c, "capacity", -1) > 0 and step > 0 and min_r > 0 and
        c["series"] > 0 and c["parallel"] > 0
    )

    %{
      c: c,
      b: b,
      t: t,
      r: r,
      cap: cap,
      q: 3600 * b["capacity_ah"] * factor(c, "capacity", -1),
      ch: ch,
      dis: dis,
      step: step
    }
  end

  @doc "RK4 step doubling with Richardson extrapolation, state ordered as SOC, RC volts, Ah, curtailed Wh, heat J."
  def integrate(m, state, net, dt) do
    n = ceil(dt / m.step)
    if n < 1 or n > 500_000, do: throw(:unsupported_circuit)

    [a, b] =
      for count <- [n, 2 * n] do
        h = dt / count

        Enum.reduce(1..count, state, fn _, y ->
          k1 = rhs(m, y, net)
          k2 = rhs(m, add(y, k1, h / 2), net)
          k3 = rhs(m, add(y, k2, h / 2), net)
          k4 = rhs(m, add(y, k3, h), net)

          Enum.zip_with([y, k1, k2, k3, k4], fn [x, a, b, c, d] ->
            x + h * (a + 2 * b + 2 * c + d) / 6
          end)
        end)
      end

    Enum.zip_with(a, b, &(&2 + (&2 - &1) / 15))
  end

  defp add(y, k, h), do: Enum.zip_with(y, k, &(&1 + h * &2))

  defp terminal(m, state, net) do
    {i, x, r, _} = operating_point(m, state, net)
    {i * m.c["parallel"], (x - i * r) * m.c["series"]}
  end

  defp operating_point(m, [z, v | _], net) do
    b = m.b
    c = m.c
    scale = c["series"] * c["parallel"]
    at = fn xs -> interpolate(b["soc"], xs, min(1, max(0, z))) end
    entropy = at.(b["entropy_v_k"])
    x = at.(b["ocv_v"]) + (m.t - b["reference_k"]) * entropy - v
    r = at.(if net < 0, do: m.dis, else: m.ch)
    ec = c["charge_converter_efficiency"]

    p =
      if net < 0,
        do: -net / (scale * c["discharge_converter_efficiency"]),
        else: -net * ec / scale

    [lo, hi] = if net < 0, do: b["discharge_window_k"], else: b["charge_window_k"]
    d = x * x - 4 * r * p
    check(x > 0 and d >= 0)
    requested = (x - :math.sqrt(d)) / (2 * r)

    i =
      cond do
        net < 0 ->
          check(
            m.t >= lo and m.t <= hi and z >= 0 and requested <= b["discharge_a"] + 1.0e-8 and
              x - r * requested >= b["min_v"] - 1.0e-8
          )

          requested

        m.t < lo or m.t > hi or z >= 1 ->
          0.0

        true ->
          min(0, max(requested, max(-b["charge_a"], (x - b["max_v"]) / r)))
      end

    {i, x, r, entropy}
  end

  defp rhs(m, [_, v | _] = state, net) do
    {i, x, r, entropy} = operating_point(m, state, net)
    c = m.c
    scale = c["series"] * c["parallel"]
    ec = c["charge_converter_efficiency"]
    {dv, loss} = if m.r > 0, do: {(i - v / m.r) / m.cap, v * v / m.r}, else: {0.0, 0.0}

    [
      -i / m.q,
      dv,
      abs(i) * c["parallel"] / 3600,
      if(net > 0, do: max(0, net + i * (x - r * i) * scale / ec) / 3600, else: 0.0),
      scale * (i * i * r + loss - i * m.t * entropy)
    ]
  end
end
