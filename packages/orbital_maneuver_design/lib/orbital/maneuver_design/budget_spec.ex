defmodule Orbital.ManeuverDesign.BudgetSpec do
  @moduledoc "Mission delta-v budget and per-firing evidence."
  use Orbital.Artifact.Spec,
    contract: "delta_v_budget.v1",
    family: "delta_v_budget",
    version: 1,
    nested_contracts: []

  alias Orbital.ManeuverDesign.PropellantMath
  schema_contract_field()
  field(:system_digest, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256())
  field(:catalog_sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256())
  field(:design_sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256())
  field(:g0_m_s2, :number, required: true, const: 9.80665)
  field(:status, enum(~w(pass fail)), required: true)

  field :failures, list_of(:object), required: true do
    field(:entry_index, :integer, min: 0, required: true)
    field(:reason, enum(~w(propellant_exhausted thruster_limit)), required: true)
    field(:shortfall_kg, :number, min: 0)
    field(:shortfall_m_s, :number, min: 0)
  end

  field(:dry_mass_basis, enum(~w(basic predicted with_system_margin)), required: true)
  field(:mass_budget_sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256())
  field(:dry_mass_kg, :number, min: 0, required: true)
  field(:loaded_kg, :number, min: 0, required: true)
  field(:max_load_kg, :number, min: 0, required: true)

  field :reserves, list_of(:object), required: true do
    field(:name, :string, required: true)
    field(:source, :string, required: true)
    field(:basis, enum(~w(kg fraction_of_max_load)), required: true)
    field(:value, :number, min: 0, required: true)
    field(:mass_kg, :number, min: 0, required: true)
  end

  field :rows, list_of(:object), required: true do
    field(:entry_index, :integer, min: 0, required: true)
    field(:category, :string, required: true)
    field(:phase, :string, required: true)
    field(:mode, :string, required: true)
    field(:isp_s, :number, min: 0, required: true)
    field(:base_delta_v_m_s, :number, min: 0, required: true)
    field(:margin_delta_v_m_s, :number, min: 0, required: true)
    field(:total_delta_v_m_s, :number, min: 0, required: true)
    field(:margin_propellant_kg, :number, min: 0, required: true)
    field(:required_propellant_kg, :number, min: 0, required: true)
    field(:mass_before_kg, :number, min: 0, required: true)
    field(:mass_after_kg, :number, min: 0, required: true)
    field(:propellant_used_kg, :number, min: 0, required: true)
    field(:usable_remaining_kg, :number, min: 0, required: true)
    field(:cumulative_propellant_kg, :number, min: 0, required: true)
    field(:firing_basis, enum(~w(actual inferred allocation)), required: true)
    field(:source, one_of([:string, :map]), required: true)
    field(:allocation, :map)
    field(:plan_mass_offset_kg, :number)
    field(:burn_id, :string)
    field(:window_s, :number, min: 0)

    field :unit_checks, list_of(:object), required: true do
      field(:unit, :string, required: true)
      field(:duration_s, :number, min: 0, required: true)
      field(:impulse_ns, :number, min: 0, required: true)
      field(:cumulative_ns, :number, min: 0, required: true)

      field :limits, :object, required: true do
        field(:minimum_impulse, enum(~w(pass fail unevaluated)), required: true)
        field(:qualified_impulse, enum(~w(pass fail unevaluated)), required: true)
        field(:continuous_firing, enum(~w(pass fail unevaluated)), required: true)
        field(:duty_cycle, enum(~w(pass fail unevaluated)), required: true)
      end
    end

    field(:status, enum(~w(pass fail)), required: true)
  end

  field(:propellant_used_kg, :number, min: 0, required: true)
  field(:usable_remaining_kg, :number, min: 0, required: true)
  field(:mode_isp_s, map_of(number(min: 0)), required: true)
  field(:remaining_delta_v_m_s, map_of(number(min: 0)), required: true)
  field(:unit_impulse_ns, map_of(number(min: 0)), required: true)

  def semantic_checks(b, path) do
    reserves = b["reserves"]
    total = Enum.sum_by(reserves, & &1["mass_kg"])
    wet = b["dry_mass_kg"] + b["loaded_kg"]
    floor = b["dry_mass_kg"] + total

    reserve_ok =
      Enum.all?(reserves, fn r ->
        PropellantMath.close?(
          r["mass_kg"],
          r["value"] * if(r["basis"] == "kg", do: 1, else: b["max_load_kg"])
        )
      end)

    {ledger_ok, consumed} =
      Enum.reduce(b["rows"], {true, 0}, fn r, {ok, prev} ->
        cost = r["propellant_used_kg"]
        cumulative = prev + cost

        consistent =
          r["isp_s"] == b["mode_isp_s"][r["mode"]] and row_status?(r) and
            PropellantMath.close?(wet - prev, r["mass_before_kg"]) and
            PropellantMath.close?(wet - cumulative, r["mass_after_kg"]) and
            PropellantMath.close?(cumulative, r["cumulative_propellant_kg"]) and
            PropellantMath.close?(wet - cumulative - floor, r["usable_remaining_kg"]) and
            PropellantMath.close?(
              r["total_delta_v_m_s"],
              r["base_delta_v_m_s"] + r["margin_delta_v_m_s"]
            )

        {ok and consistent, cumulative}
      end)

    failed = Enum.filter(b["rows"], &(&1["status"] == "fail"))

    failures = b["failures"]

    status_ok =
      b["status"] == if(failed == [], do: "pass", else: "fail") and
        length(failed) == length(failures) and
        Enum.all?(Enum.zip(failures, failed), fn {failure, row} ->
          row["entry_index"] == failure["entry_index"] and failure_matches?(failure, row, floor) and
            (failure["reason"] != "propellant_exhausted" or row == List.last(b["rows"]))
        end)

    capacities = b["remaining_delta_v_m_s"]

    capacity_ok =
      floor > 0 and map_size(capacities) == map_size(b["mode_isp_s"]) and
        Enum.all?(b["mode_isp_s"], fn {name, isp} ->
          isp > 0 and
            PropellantMath.close?(
              capacities[name],
              PropellantMath.capacity(b["usable_remaining_kg"], floor, isp * b["g0_m_s2"])
            )
        end)

    {impulse_ok, impulses} =
      Enum.reduce(b["rows"], {true, %{}}, fn r, acc ->
        Enum.reduce(r["unit_checks"], acc, fn c, {ok, totals} ->
          sum = Map.get(totals, c["unit"], 0) + c["impulse_ns"]
          {ok and PropellantMath.close?(sum, c["cumulative_ns"]), Map.put(totals, c["unit"], sum)}
        end)
      end)

    checks = [
      {impulse_ok and impulses == b["unit_impulse_ns"], "unit_impulse_ns"},
      {capacity_ok, "remaining_delta_v_m_s"},
      {reserve_ok and b["loaded_kg"] <= b["max_load_kg"] and total <= b["loaded_kg"], "reserves"},
      {ledger_ok and PropellantMath.close?(consumed, b["propellant_used_kg"]) and
         PropellantMath.close?(b["loaded_kg"] - total - consumed, b["usable_remaining_kg"]),
       "rows"},
      {status_ok, "status"}
    ]

    for {false, key} <- checks, do: issue(path <> "." <> key, "inconsistent mission budget")
  end

  defp failure_matches?(%{"reason" => "propellant_exhausted"} = failure, row, floor)
       when floor > 0 do
    shortfall = row["required_propellant_kg"] - row["usable_remaining_kg"]

    expected =
      PropellantMath.shortfall_dv(
        row["total_delta_v_m_s"],
        row["usable_remaining_kg"],
        floor,
        row["isp_s"],
        PropellantMath.margin_fraction(row["allocation"]),
        max(0, shortfall)
      )

    row["unit_checks"] == [] and row["propellant_used_kg"] == 0 and shortfall > 0 and
      PropellantMath.close?(shortfall, failure["shortfall_kg"]) and
      PropellantMath.close?(expected, failure["shortfall_m_s"])
  end

  defp failure_matches?(%{"reason" => "thruster_limit"}, row, _) do
    Enum.any?(row["unit_checks"], fn c -> "fail" in Map.values(c["limits"]) end)
  end

  defp failure_matches?(_, _, _), do: false

  defp row_status?(r) do
    limit_failed = Enum.any?(r["unit_checks"], fn c -> "fail" in Map.values(c["limits"]) end)
    charged = r["propellant_used_kg"]
    required = r["required_propellant_kg"]

    fraction = PropellantMath.margin_fraction(r["allocation"])

    valid_margin =
      PropellantMath.close?(
        r["margin_propellant_kg"],
        (required - r["margin_propellant_kg"]) * fraction
      )

    valid_margin and
      case r["status"] do
        "pass" -> not limit_failed and PropellantMath.close?(charged, required)
        "fail" -> limit_failed or (charged == 0 and required > r["usable_remaining_kg"])
      end
  end
end
