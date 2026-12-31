defmodule Orbital.ManeuverDesign.Budget.Replay do
  @moduledoc false
  alias Orbital.ManeuverDesign.PropellantMath
  alias Orbital.Propulsion

  def run(system, demands, pending) do
    initial = %{
      usable: system.usable_kg,
      consumed: 0.0,
      impulses: %{},
      rows: [],
      entry: nil,
      exhausted: false,
      burns: MapSet.new(),
      window_duration_s: 0.0
    }

    final =
      Enum.reduce_while(demands, initial, fn demand, state ->
        mass = system.floor_kg + state.usable
        guard_row(state, mass, demand.index, demand.key, demand.stale_mass)
        updated = charge(system, system.modes[demand.fields["mode"]], demand, mass, state)
        if updated.exhausted, do: {:halt, updated}, else: {:cont, updated}
      end)

    if pending && !final.exhausted do
      {index, key, stale, reason} = pending
      guard_row(final, system.floor_kg + final.usable, index, key, stale)
      throw({:budget_error, {reason, index}})
    end

    capacities =
      Map.new(system.modes, fn {name, p} ->
        {name, PropellantMath.capacity(final.usable, system.floor_kg, p.isp_s * Propulsion.g0())}
      end)

    {:ok, Map.put(%{final | rows: Enum.reverse(final.rows)}, :capacities, capacities)}
  catch
    {:budget_error, reason} -> {:error, reason}
  end

  defp guard_row(state, mass, index, key, stale) do
    if key && MapSet.member?(state.burns, key),
      do: throw({:budget_error, {:duplicate_plan_burn, index}})

    if stale && abs(stale - mass) > max(0.001, mass * 1.0e-6),
      do: throw({:budget_error, {:stale_finite_plan, index}})
  end

  defp cost({:finite, dv, duration}, point, _) do
    {dv, dv, duration * point.mass_flow_kg_s, duration, "actual", 0, 0}
  end

  defp cost({:impulse, dv}, point, mass) do
    used = PropellantMath.propellant(mass, dv, point.isp_s * Propulsion.g0())
    {dv, dv, used, used / point.mass_flow_kg_s, "inferred", 0, 0}
  end

  defp cost({:allocation, {metric, v, factor}, margin, value}, point, mass) do
    base = v * factor

    total =
      case margin do
        :count_factor -> base * value
        :delta_v_fraction -> base * (1 + value)
        _ -> base
      end

    {base_dv, total_dv, nominal} =
      if metric == :mass,
        do: {0, 0, base},
        else: {base, total, PropellantMath.propellant(mass, total, point.isp_s * Propulsion.g0())}

    fraction = if margin == :propellant_fraction, do: value, else: 0
    margin_kg = if margin == :propellant_fraction, do: nominal * value, else: 0
    required = nominal + margin_kg

    {base_dv, total_dv, required, required / point.mass_flow_kg_s, "allocation", margin_kg,
     fraction}
  end

  defp charge(system, point, demand, mass, state) do
    index = demand.index
    burns = if demand.key, do: MapSet.put(state.burns, demand.key), else: state.burns
    {base, total, required, duration, basis, margin_kg, fraction} = cost(demand.cost, point, mass)
    shortfall = max(0.0, required - state.usable)
    exhausted = shortfall > 2.0e-14 * max(state.usable, required)
    charged = if exhausted, do: 0.0, else: min(required, state.usable)
    usable = state.usable - charged
    cumulative = state.consumed + charged

    window_duration =
      if state.entry == index, do: state.window_duration_s + duration, else: 0.0 + duration

    {checks, impulses} =
      if exhausted,
        do: {[], state.impulses},
        else:
          unit_checks(
            point,
            duration,
            basis,
            demand.fields["window_s"],
            window_duration,
            state.impulses
          )

    failure =
      cond do
        exhausted ->
          %{
            "entry_index" => index,
            "reason" => "propellant_exhausted",
            "shortfall_kg" => shortfall,
            "shortfall_m_s" =>
              PropellantMath.shortfall_dv(
                total,
                state.usable,
                system.floor_kg,
                point.isp_s,
                fraction,
                shortfall
              )
          }

        Enum.any?(checks, fn c -> "fail" in Map.values(c["limits"]) end) ->
          %{"entry_index" => index, "reason" => "thruster_limit"}

        true ->
          nil
      end

    offset = if demand.before, do: mass - demand.before

    row =
      {{point.isp_s, base, total, total - base, required, margin_kg},
       {mass, system.floor_kg + usable, charged, cumulative, usable}, {basis, offset}, checks,
       failure}

    %{
      state
      | rows: [row | state.rows],
        burns: burns,
        window_duration_s: window_duration,
        usable: usable,
        consumed: cumulative,
        impulses: impulses,
        entry: index,
        exhausted: exhausted
    }
  end

  defp unit_checks(point, duration, basis, window, window_duration, impulses) do
    Enum.map_reduce(point.units, impulses, fn unit, acc ->
      id = unit["id"]
      impulse = unit["thrust_n"] * duration
      cumulative = Map.get(acc, id, 0) + impulse

      limits = %{
        "minimum_impulse" =>
          verdict(basis == "actual", unit["minimum_impulse_ns"], &(impulse >= &1)),
        "continuous_firing" =>
          verdict(basis == "actual", unit["max_firing_s"], &(duration <= &1)),
        "qualified_impulse" => verdict(true, unit["qualified_impulse_ns"], &(cumulative <= &1)),
        "duty_cycle" =>
          verdict(window != nil, unit["max_duty_fraction"], &(window_duration <= window * &1))
      }

      {%{
         "unit" => id,
         "duration_s" => duration,
         "impulse_ns" => impulse,
         "cumulative_ns" => cumulative,
         "limits" => limits
       }, Map.put(acc, id, cumulative)}
    end)
  end

  defp verdict(true, limit, test) when is_number(limit),
    do: if(test.(limit), do: "pass", else: "fail")

  defp verdict(_, _, _), do: "unevaluated"
end
