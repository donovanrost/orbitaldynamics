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
    rows = Enum.zip_with(demands, final.rows, &row/2)
    failures = for {_, _, _, _, failure} <- final.rows, failure != nil, do: failure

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
      "failures" => failures,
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
          {mass, after_mass, charged, cumulative, usable}, {basis, offset}, checks, failure}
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
        "unit_checks" => checks,
        "status" => if(failure, do: "fail", else: "pass")
      })

    if offset, do: Map.put(row, "plan_mass_offset_kg", offset), else: row
  end
end
