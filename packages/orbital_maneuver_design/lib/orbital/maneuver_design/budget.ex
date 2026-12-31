defmodule Orbital.ManeuverDesign.Budget do
  @moduledoc "Forward propellant accounting for an ordered mission, using compiled fixed operating points."
  alias Orbital.ManeuverDesign.{Budget.Demand, Budget.Replay, BudgetSpec}
  alias Orbital.Propulsion

  def evaluate(system, entries) when is_list(entries) do
    {demands, pending} = Demand.decode(system, entries)

    with {:ok, final} <- Replay.run(system, demands, pending) do
      assemble(system, demands, final)
    end
  end

  def evaluate(_, _), do: {:error, :invalid_entries}

  defp assemble(system, demands, final) do
    {rows, failures} =
      Enum.zip(demands, final.rows)
      |> Enum.map_reduce([], fn {demand, result}, failures ->
        failure = failure(demand.index, elem(result, 4))
        {row(demand, result, final.ids), if(failure, do: [failure | failures], else: failures)}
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
      "rows" => rows,
      "propellant_used_kg" => final.consumed,
      "usable_remaining_kg" => final.usable,
      "remaining_delta_v_m_s" => final.capacities,
      "mode_isp_s" => Map.new(system.modes, fn {name, point} -> {name, point.isp_s} end),
      "unit_impulse_ns" => final.impulses,
      "failures" => Enum.reverse(failures),
      "status" => if(failures == [], do: "pass", else: "fail")
    }

    case BudgetSpec.issues(report) do
      [] -> {:ok, report}
      issues -> {:error, issues}
    end
  end

  defp row(
         demand,
         {{isp, base, total, margin_dv, required, margin_kg},
          {mass, after_mass, charged, cumulative, usable}, {basis, offset}, checks, failure},
         ids
       ) do
    row =
      demand.fields
      |> Map.merge(%{
        "entry_index" => demand.index,
        "isp_s" => isp,
        "base_delta_v_m_s" => base,
        "margin_delta_v_m_s" => margin_dv,
        "total_delta_v_m_s" => total,
        "mass_before_kg" => mass,
        "mass_after_kg" => after_mass,
        "required_propellant_kg" => required,
        "margin_propellant_kg" => margin_kg,
        "propellant_used_kg" => charged,
        "cumulative_propellant_kg" => cumulative,
        "usable_remaining_kg" => usable,
        "firing_basis" => basis,
        "unit_checks" => Enum.map(checks, &check(&1, ids)),
        "status" => if(failure, do: "fail", else: "pass")
      })

    if offset, do: Map.put(row, "plan_mass_offset_kg", offset), else: row
  end

  defp failure(_, nil), do: nil
  defp failure(index, :limit), do: %{"entry_index" => index, "reason" => "thruster_limit"}

  defp failure(index, {kg, dv}),
    do: %{
      "entry_index" => index,
      "reason" => "propellant_exhausted",
      "shortfall_kg" => kg,
      "shortfall_m_s" => dv
    }

  defp check({unit, duration, impulse, cumulative, {minimum, continuous, qualified, duty}}, ids) do
    %{
      "unit" => elem(ids, unit),
      "duration_s" => duration,
      "impulse_ns" => impulse,
      "cumulative_ns" => cumulative,
      "limits" => %{
        "minimum_impulse" => verdict(minimum),
        "continuous_firing" => verdict(continuous),
        "qualified_impulse" => verdict(qualified),
        "duty_cycle" => verdict(duty)
      }
    }
  end

  defp verdict(nil), do: "unevaluated"
  defp verdict(true), do: "pass"
  defp verdict(false), do: "fail"
end
