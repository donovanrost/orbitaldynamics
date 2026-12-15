defmodule Orbital.ManeuverDesign.Budget do
  @moduledoc "Forward propellant accounting for an ordered mission, using compiled fixed operating points."
  alias Orbital.ManeuverDesign.{Budget.Demand, PropellantMath, BudgetSpec}
  alias Orbital.Propulsion

  def evaluate(system, entries) when is_list(entries) do
    initial = %{
      usable: system.usable_kg,
      consumed: 0.0,
      impulses: %{},
      rows: [],
      failures: [],
      exhausted: false,
      burns: MapSet.new(),
      window_duration_s: 0.0
    }

    final =
      Enum.reduce_while(Enum.with_index(entries), initial, fn {entry, index}, state ->
        next = evaluate_entry(entry, index, system, state)
        if next.exhausted, do: {:halt, next}, else: {:cont, next}
      end)

    capacities =
      Map.new(system.modes, fn {name, p} ->
        {name, PropellantMath.capacity(final.usable, system.floor_kg, p.isp_s * Propulsion.g0())}
      end)

    report = %{
      "schema_contract" => "delta_v_budget.v1",
      "system_digest" => system.digest,
      "catalog_sha256" => system.catalog_sha256,
      "design_sha256" => system.design_sha256,
      "g0_m_s2" => Propulsion.g0(),
      "mass_budget_sha256" => system.mass_budget_sha256,
      "dry_mass_basis" => system.dry_mass_basis,
      "dry_mass_kg" => system.dry_mass_kg,
      "loaded_kg" => system.loaded_kg,
      "max_load_kg" => system.max_load_kg,
      "reserves" => system.reserves,
      "rows" => Enum.reverse(final.rows),
      "propellant_used_kg" => final.consumed,
      "usable_remaining_kg" => final.usable,
      "remaining_delta_v_m_s" => capacities,
      "mode_isp_s" => Map.new(system.modes, fn {name, point} -> {name, point.isp_s} end),
      "unit_impulse_ns" => final.impulses,
      "failures" => Enum.reverse(final.failures),
      "status" => if(final.failures == [], do: "pass", else: "fail")
    }

    case BudgetSpec.issues(report) do
      [] -> {:ok, report}
      issues -> {:error, issues}
    end
  catch
    {:budget_error, reason} -> {:error, reason}
  end

  def evaluate(_, _), do: {:error, :invalid_entries}

  defp evaluate_entry(entry, index, system, state) do
    Demand.check(
      is_map(entry) and Enum.all?(~w(mode category phase), &Demand.text?(entry[&1])),
      :invalid_entry
    )

    point = system.modes[entry["mode"]]
    Demand.check(point != nil, :unknown_mode)

    window = entry["window_s"]
    Demand.check(is_nil(window) or (is_number(window) and window > 0), :invalid_duty_window)

    Enum.reduce_while(
      Demand.expand(entry, point),
      %{state | window_duration_s: 0.0},
      fn demand, acc ->
        updated = charge(system, point, demand, index, acc)
        if updated.exhausted, do: {:halt, updated}, else: {:cont, updated}
      end
    )
  catch
    {:budget_error, reason} -> throw({:budget_error, {reason, index}})
  end

  defp charge(system, point, demand, index, state) do
    burns =
      case demand["burn"] do
        nil ->
          state.burns

        burn ->
          key = {burn["epoch_scale"], burn["epoch_s"], burn["id"]}
          Demand.check(not MapSet.member?(state.burns, key), :duplicate_plan_burn)
          MapSet.put(state.burns, key)
      end

    mass = system.floor_kg + state.usable
    {base, total, required, duration, basis, extra} = Demand.cost(demand, point, mass)
    margin_kg = Map.get(extra, "margin_propellant_kg", 0)
    shortfall = max(0.0, required - state.usable)
    exhausted = shortfall > 2.0e-14 * max(state.usable, required)
    charged = if exhausted, do: 0.0, else: min(required, state.usable)
    usable = state.usable - charged
    cumulative = state.consumed + charged

    window_duration = state.window_duration_s + duration

    {checks, impulses} =
      if exhausted,
        do: {[], state.impulses},
        else:
          unit_checks(point, duration, basis, demand["window_s"], window_duration, state.impulses)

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
                PropellantMath.margin_fraction(extra["allocation"]),
                shortfall
              )
          }

        Enum.any?(checks, fn c -> "fail" in Map.values(c["limits"]) end) ->
          %{"entry_index" => index, "reason" => "thruster_limit"}

        true ->
          nil
      end

    row =
      Map.take(demand, ~w(mode category phase source window_s))
      |> Map.merge(extra)
      |> Map.merge(%{
        "entry_index" => index,
        "isp_s" => point.isp_s,
        "base_delta_v_m_s" => base,
        "margin_delta_v_m_s" => total - base,
        "total_delta_v_m_s" => total,
        "mass_before_kg" => mass,
        "mass_after_kg" => system.floor_kg + usable,
        "required_propellant_kg" => required,
        "margin_propellant_kg" => margin_kg,
        "propellant_used_kg" => charged,
        "cumulative_propellant_kg" => cumulative,
        "usable_remaining_kg" => usable,
        "firing_basis" => basis,
        "unit_checks" => checks,
        "status" => if(failure, do: "fail", else: "pass")
      })

    %{
      state
      | rows: [row | state.rows],
        burns: burns,
        window_duration_s: window_duration,
        usable: usable,
        consumed: cumulative,
        impulses: impulses,
        failures: if(failure, do: [failure | state.failures], else: state.failures),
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
