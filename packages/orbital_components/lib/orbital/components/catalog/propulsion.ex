defmodule Orbital.Components.Catalog.Propulsion do
  @moduledoc "Inputs and limits of the fixed operating point and single-pool tank models."

  def declarations do
    [
      declaration(
        "thruster",
        "fixed_operating_point_v1",
        "thruster",
        [{"thrust_n", "N"}, {"isp_s", "s"}],
        [
          {"minimum_impulse_ns", "N.s"},
          {"max_firing_s", "s"},
          {"qualified_impulse_ns", "N.s"},
          {"max_duty_fraction", "1"},
          {"rated_power_w", "W"}
        ],
        "Pressure and power curves, pulse losses, thermal transients, plume effects, PPU coupling and torque are outside the fixed vacuum rating."
      ),
      declaration(
        "tank",
        "single_pool_v1",
        "propellant_tank",
        [{"max_load_kg", "kg"}],
        [{"volume_m3", "m3"}, {"density_kg_m3", "kg/m3"}],
        "One homogeneous pool omits pressurant mass, dissolution, blowdown and mixture ratio."
      )
    ]
  end

  defp declaration(id, variant, kind, required, optional, limit) do
    parameters =
      for {ratings, mandatory} <- [{required, true}, {optional, false}],
          {key, unit} <- ratings,
          into: %{},
          do:
            {key,
             %{
               "unit" => unit,
               "required" => mandatory,
               "property" => key,
               "description" => String.replace(key, "_", " ")
             }}

    effect = fn key, text ->
      %{"id" => key, "description" => text, "properties" => [], "conditions" => []}
    end

    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => "propulsion." <> id, "variant" => variant},
      "component_kinds" => [kind],
      "binding_parameters" => parameters,
      "not_represented" => [effect.("operating_regime", limit)],
      "out_of_scope" => [effect.("dry_mass", "Spacecraft dry mass is a sourced assembly input.")]
    }
  end
end
