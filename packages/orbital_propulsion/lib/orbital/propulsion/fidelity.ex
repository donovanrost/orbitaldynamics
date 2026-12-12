defmodule Orbital.Propulsion.Fidelity do
  @moduledoc "Catalog parameters and unmodelled effects for fixed vacuum performance and tank loading."

  def declarations do
    [
      declaration(
        "thruster",
        "fixed_operating_point_v1",
        "thruster",
        [
          {"thrust_n", "thrust", "N", true,
           "Vacuum force of one firing unit at the selected operating point."},
          {"isp_s", "specific_impulse", "s", true,
           "Vacuum thrust divided by propellant weight flow at standard gravity."},
          {"minimum_impulse_ns", "minimum_impulse_bit", "N.s", false,
           "Minimum qualified impulse for one firing."},
          {"max_firing_s", "max_continuous_firing", "s", false,
           "Maximum uninterrupted firing duration."},
          {"qualified_impulse_ns", "qualified_total_impulse", "N.s", false,
           "Lifetime delivered impulse per physical unit."},
          {"max_duty_fraction", "duty_fraction", "1", false,
           "Maximum fraction of an averaging window spent firing."},
          {"rated_power_w", "input_power", "W", false,
           "Electrical input power at the rated performance point."}
        ],
        [
          effect(
            "pressure_dependence",
            "A pin selects one pressure rating. Pressure does not evolve during burns.",
            ~w(thrust specific_impulse),
            ~w(inlet_pressure)
          ),
          effect(
            "power_throttling",
            "The operating point omits throttling curves and power-processing losses.",
            ~w(input_power),
            ~w(input_power)
          ),
          effect(
            "pulse_efficiency",
            "Minimum impulse and firing limits do not model pulse-mode Isp losses.",
            ~w(minimum_impulse_bit max_continuous_firing duty_fraction),
            []
          ),
          effect(
            "temperature",
            "Catalyst-bed temperature and thermal recovery are unmodelled.",
            [],
            ~w(temperature)
          ),
          effect(
            "plume",
            "Installed plume losses require a sourced mode efficiency.",
            ~w(plume_impingement),
            []
          ),
          effect(
            "torque",
            "The resultant force excludes off-axis torque and attitude dynamics.",
            ~w(moment_arm),
            []
          )
        ]
      ),
      declaration(
        "tank",
        "single_pool_v1",
        "propellant_tank",
        [
          {"max_load_kg", "max_propellant_load", "kg", true, "Maximum loaded propellant mass."},
          {"volume_m3", "volume", "m3", false,
           "Tank internal volume available to propellant and ullage."},
          {"density_kg_m3", "density", "kg/m3", false,
           "Fluid density at the assumed loading condition."}
        ],
        [
          effect(
            "pressurant",
            "Tank volume and density determine ullage. Pressurant dynamics, dissolution and blowdown are omitted.",
            ~w(volume density),
            []
          ),
          effect(
            "mixture",
            "The homogeneous load has no mixture-ratio control.",
            ~w(mixture_ratio),
            []
          ),
          effect(
            "multiple_pools",
            "All modes draw from a single pool.",
            ~w(max_propellant_load),
            []
          )
        ]
      )
    ]
  end

  defp effect(id, description, properties, conditions),
    do: %{
      "id" => id,
      "description" => description,
      "properties" => properties,
      "conditions" => conditions
    }

  defp declaration(id, variant, kind, parameters, limits) do
    bound =
      Map.new(parameters, fn {key, property, unit, required, description} ->
        {key,
         %{
           "property" => property,
           "unit" => unit,
           "required" => required,
           "description" => description
         }}
      end)

    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => "propulsion." <> id, "variant" => variant},
      "component_kinds" => [kind],
      "binding_parameters" => bound,
      "not_represented" => limits,
      "out_of_scope" => [
        effect(
          "dry_mass",
          "Part mass enters the separately sourced assembly dry mass.",
          ~w(mass),
          []
        )
      ]
    }
  end
end
