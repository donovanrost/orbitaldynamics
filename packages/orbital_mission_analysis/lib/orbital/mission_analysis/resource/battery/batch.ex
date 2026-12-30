defmodule Orbital.MissionAnalysis.Resource.Battery.Batch do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Path.Result
  alias Orbital.MissionAnalysis.Resource.{Battery, Generation.Declared}
  alias Battery.Circuit

  alias Orbital.MissionAnalysis.Resource.Native

  @chunk 64
  @minimum 16

  # Declared power is independent of state and attitude callbacks. Keep
  # the descriptors across segment changes so short phases can batch too.
  def chunks(intervals, %Battery.Session{generation_module: Declared, known_parameters: true} = s)
      when s.storage == :energy or
             (s.circuit.direct == false and is_number(s.circuit.temperature)),
      do: Stream.chunk_every(intervals, @chunk)

  def chunks(_, _), do: nil

  def prefix(rows, state, session, remaining) do
    n = Budget.lookahead_limit(min(length(rows), remaining))

    if n >= @minimum do
      prefix = if n == length(rows), do: rows, else: Enum.take(rows, n)

      case prepare(prefix, state, session) do
        nil ->
          []

        prepared ->
          Budget.count_stage("battery_declared_intervals", n)
          prepared
      end
    else
      []
    end
  end

  def prepare(rows, state, s) do
    with drives when is_list(drives) <- forcing(rows, s, []),
         results when is_list(results) <- kernel(s, state, drives) do
      Enum.zip(drives, results)
    end
  end

  defp forcing([], _, out), do: Enum.reverse(out)

  defp forcing(
         [
           {%{mode: %{"parameters" => %{"power_load_w" => load} = params}, phase: key}, a, b}
           | rows
         ],
         s,
         out
       )
       when is_number(load) and load >= 0 and load <= 1.0e12 and
              not is_map_key(params, "sheddable_w") and b > a do
    with phase when is_number(phase) <- s.configuration["phase_load_w"][key],
         {:ok, g, _} <- Declared.evaluate(%{epoch_s: a + (b - a) / 2}, s.generation_session) do
      forcing(rows, s, [{b - a, g, load, phase} | out])
    else
      _ -> nil
    end
  end

  defp forcing(_, _, _), do: nil

  defp kernel(%{storage: :energy} = s, state, rows) do
    {config, initial} = store(s, state)
    Native.energy(config, initial, rows)
  end

  defp kernel(%{circuit: cell}, state, rows) do
    {tables, ratings, controls, initial} = pack(cell, state)
    Native.circuit(tables, ratings, controls, initial, rows)
  end

  # Only the built-in declared provider is safe to consult before admission.
  # Returning nil preserves the thermal-only path for a heater with callbacks.
  def paired(
        %Battery.Session{generation_module: Declared, known_parameters: true} = s,
        state,
        segment,
        times,
        node,
        input
      )
      when s.storage == :energy or s.circuit.direct == false do
    intervals = for [a, b] <- Enum.chunk_every(times, 2, 1, :discard), do: {segment, a, b}

    with drives when is_list(drives) <- forcing(intervals, s, []) do
      rows =
        if s.storage == :energy do
          {config, initial} = store(s, state)
          Native.paired_energy(input, drives, config, initial)
        else
          Native.paired_circuit(input, drives, pack(s.circuit, state), node)
        end

      Enum.zip_with(rows, drives, fn {thermal, electric}, drive -> {thermal, drive, electric} end)
    end
  end

  def paired(_, _, _, _, _, _), do: nil

  defp store(s, state) do
    c = s.configuration

    {
      {c["capacity_wh"], c["reserve_wh"], c["charge_efficiency"], c["discharge_efficiency"],
       s.charge_limit, s.discharge_limit},
      {state["energy_wh"], state["unserved_wh"], state["curtailed_wh"]}
    }
  end

  defp pack(cell, state) do
    c = Circuit.native(cell)

    {
      {c.z, c.t, c.u, c.entropy, c.r1, c.charge, c.discharge},
      {{c.reference, c.rc, c.q, c.ns, c.np}, {c.min_v, c.max_v, c.charge_a, c.discharge_a}},
      {c.cw, c.dw, c.ec, c.ed, c.reserve, c.temperature},
      {state["soc"], state["polarization_v"], state["throughput_ah"], state["heat_j"],
       state["unserved_wh"], state["curtailed_wh"]}
    }
  end

  def result(
        {{_, g, l, p},
         {{e, u, c}, power, reserve, supply, margin, crossing, {cap, prev, raw, zero, clipped}}},
        state,
        s
      ) do
    cfg = s.configuration
    old = state["energy_wh"]

    next = %{
      "energy_wh" => if(cap, do: cfg["capacity_wh"], else: e),
      "unserved_wh" => u,
      "curtailed_wh" => c
    }

    # The incoming operand wins equal minima. Restore integer terms for
    # artifact identity without recomputing any balance in the adapter.
    reserve =
      if prev and is_integer(old) and is_integer(cfg["reserve_wh"]),
        do: trunc(reserve),
        else: reserve

    checks = [
      Circuit.check("battery_reserve", reserve, "Wh"),
      Circuit.check("battery_energy_supply", if(raw, do: old, else: supply), "Wh")
    ]

    checks =
      if margin do
        integral =
          is_integer(s.discharge_limit) and
            (zero or (is_integer(g) and is_integer(l) and is_integer(p)))

        checks ++
          [
            Circuit.check(
              "battery_discharge_power",
              if(integral, do: trunc(margin), else: margin),
              "W"
            )
          ]
      else
        checks
      end

    # Division always yields a float. A zero discharge rating instead
    # selects the nonnegative multiplication branch, including integer zero.
    integer_bus =
      cond do
        not clipped -> is_integer(g) and is_integer(l) and is_integer(p)
        zero -> is_integer(s.charge_limit)
        true -> is_integer(s.discharge_limit)
      end

    power =
      if power >= 0 and is_integer(cfg["charge_efficiency"]) and integer_bus,
        do: trunc(power),
        else: power

    {next,
     Result.build(checks, %{
       "load_w" => l + p,
       "generation_w" => g,
       "generation_evidence" => %{"model" => "declared_bus_power"},
       "battery_power_w" => power,
       "reserve_crossing_offset_s" => crossing || :null
     })}
  end

  def result(
        {{_, g, l, p},
         {{z, v, ah, total, u, c}, {volts, amps, heat, n, cv},
          {reserve, supply, temp, capability}, limit}},
        _state,
        s
      ) do
    next = %{
      "soc" => z,
      "polarization_v" => v,
      "throughput_ah" => ah,
      "heat_j" => total,
      "unserved_wh" => u,
      "curtailed_wh" => c
    }

    {crossing, reason} = limit || {:null, :null}

    checks = [
      Circuit.check("battery_reserve", reserve, "1"),
      Circuit.check("battery_energy_supply", supply, "Wh")
    ]

    checks =
      if temp do
        checks ++
          [
            Circuit.check("battery_discharge_temperature", temp, "K"),
            %{
              Circuit.check("battery_discharge_capability", capability, "W")
              | details: %{"reason" => reason, "crossing_offset_s" => crossing}
            }
          ]
      else
        checks
      end

    {next,
     Result.build(checks, %{
       "load_w" => l + p,
       "generation_w" => g,
       "generation_evidence" => %{"model" => "declared_bus_power"},
       "cell_temperature_k" => s.circuit.temperature,
       "terminal_v" => volts,
       "current_a" => amps,
       "heat_j" => heat,
       "substeps" => n,
       "cv_substeps" => cv,
       "capability_crossing_offset_s" => crossing
     })}
  end
end
