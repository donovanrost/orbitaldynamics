defmodule Orbital.Link.Antenna.Component do
  @moduledoc """
  Scalar gain-pattern variants for a resolved antenna catalog binding.
  Polarization, noise and operating geometry are separate inputs to the link.
  """
  alias Orbital.Link.Antenna

  @doc "Construct the named pattern from the exact parameter map returned by Components.resolve/2."
  def pattern("cosine_patch_v1", %{
        "peak_gain_dbi" => peak,
        "hpbw_deg" => width,
        "floor_dbi" => floor
      }),
      do: Antenna.cosine_hpbw(peak, width, floor)

  def pattern("aperture_dish_v1", %{
        "diameter_m" => diameter,
        "frequency_hz" => frequency,
        "efficiency" => efficiency,
        "floor_dbi" => floor
      }) do
    peak = Antenna.aperture_gain_dbi(diameter, frequency, efficiency)
    width = Antenna.half_power_beamwidth_deg(diameter, frequency)
    Antenna.gaussian(peak, width, floor)
  end

  @doc "Model fidelity declarations for the two bound variants."
  def fidelity_declarations do
    floor = {"floor_dbi", "dBi", "Absolute gain floor for the unmodelled back and side lobes."}

    [
      declaration("cosine_patch_v1", [
        {"peak_gain_dbi", "dBi", "Absolute boresight power gain."},
        {"hpbw_deg", "deg",
         "Full width at half power (3.0103 dB loss at half-width), with the absolute floor applied."},
        floor
      ]),
      declaration("aperture_dish_v1", [
        {"diameter_m", "m",
         "Physical aperture diameter D. Full beamwidth is 70λ/D degrees; the Gaussian main lobe loses 12(θ/beamwidth)² dB."},
        {"frequency_hz", "Hz", "Reference frequency for wavelength."},
        {"efficiency", "1", "Effective to physical aperture area ratio."},
        floor
      ])
    ]
  end

  defp declaration(variant, fields) do
    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => "link.antenna", "variant" => variant},
      "component_kinds" => ["antenna"],
      "binding_parameters" =>
        Map.new(fields, fn {name, unit, description} ->
          {name,
           %{"unit" => unit, "required" => true, "property" => name, "description" => description}}
        end),
      "not_represented" => [
        %{
          "id" => "angular_response",
          "properties" => ~w(pattern_cut cross_polar_pattern off_axis_axial_ratio),
          "conditions" => [],
          "description" =>
            "Gain follows a scalar symmetric lobe with a finite floor at one frequency."
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "installation",
          "properties" =>
            ~w(g_over_t system_temperature blockage mutual_coupling near_field temperature frequency_dependence),
          "conditions" => [],
          "description" =>
            "The gain pattern alone does not model installed fields, band variation, receiver noise or temperature."
        }
      ]
    }
  end
end
