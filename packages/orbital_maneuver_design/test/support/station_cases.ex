defmodule Orbital.ManeuverDesign.StationCases do
  @moduledoc false
  alias Orbital.{Propulsion, ManeuverDesign.StationKeeping}
  alias Orbital.Astro.{Scenario, Environment.Ephemeris}
  alias Orbital.Astro.Propagators.Numerical

  alias Orbital.Astro.ForceModels.{
    GravityField,
    ThirdBody,
    SolarRadiationPressure,
    AtmosphericDrag
  }

  alias Orbital.Foundation.{Epoch, Frame, StateVector, CentralBody}
  alias Orbital.ManeuverDesign.Problem
  alias StationKeeping.{Geo, Altitude}

  def build(kind, days, degrees, opts \\ []) do
    seconds = days * 86400
    slot = degrees * :math.pi() / 180

    design =
      Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")
      |> File.read!()
      |> JSON.decode!()

    conditions =
      Application.app_dir(
        :orbital_components,
        "priv/examples/propulsion_spacecraft_conditions.json"
      )
      |> File.read!()
      |> JSON.decode!()

    {:ok, compiled} = Propulsion.compile(design, Orbital.Components.Catalog.load!())
    {:ok, %{system: sys}} = Propulsion.instantiate(compiled, conditions)
    body = CentralBody.earth()

    epoch =
      Epoch.new!(if(kind == "geo" and days >= 365, do: 820_411_200, else: 820_497_600), :tai)

    r = if kind == "geo", do: 42164.17, else: Keyword.get(opts, :radius, 6778.1363)
    v = :math.sqrt(body.mu_km3_s2 / r)

    sc =
      Propulsion.spacecraft(sys,
        area_m2: 0.2,
        drag_coefficient: 2.2,
        solar_radiation_pressure_area_m2: 0.5,
        solar_radiation_pressure_coefficient: 1.3
      )

    s =
      Scenario.new!(
        :station_keeping,
        sc,
        StateVector.new!({r, 0, 0}, {0, v, 0}, epoch, Frame.earth_inertial_j2000()),
        duration_s: seconds,
        output_step_s: 1200
      )

    {forces, policy, cap} =
      if kind == "geo" do
        packages = Path.expand("../../..", __DIR__)

        {:ok, k} =
          Ephemeris.load(
            Path.join(packages, "orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")
          )

        handles =
          for name <- [:sun, :moon] do
            {:ok, h} =
              Ephemeris.prepare(
                k,
                name,
                :earth,
                {Epoch.shift(epoch, -100), Epoch.shift(epoch, seconds + 100)},
                axes: :eci_j2000,
                outputs: :position
              )

            {name, h}
          end

        bodies =
          for {name, h} <- handles,
              do:
                {h, if(name == :sun, do: 132_712_440_041.27942, else: 4902.80011845755),
                 "NAIF gm_de440.tpc"}

        {:ok, f} =
          GravityField.Coefficients.load(
            Path.join(
              packages,
              "orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/goce20.gfc"
            ),
            degree: Keyword.get(opts, :degree, 4)
          )

        # Synthetic Earth angle places the initial inertial radius over the slot.
        # The independent DE440 lunar and solar phases retain the fixture epoch.
        frame = {:uniform_rotation, epoch, -slot, 7.292115e-5}

        {[
           {GravityField, [field: f, body_frame: frame]},
           {ThirdBody, bodies},
           {SolarRadiationPressure, handles}
         ],
         {Geo,
          Map.merge(
            %{
              longitude_rad: slot,
              half_width_rad: :math.pi() / 3600,
              body_frame: frame,
              cycle_s: 7 * 86400,
              eccentricity_target: 0.00013
            },
            Keyword.get(opts, :geo, %{})
          )}, 1800}
      else
        {[
           {Numerical.Gravity, [degree: 2]},
           {AtmosphericDrag, drag_options(kind, epoch, days, opts)}
         ], {Altitude, %{band_km: {r - 0.3, r + 0.3}}}, 120}
      end

    p = Problem.new(s, forces, {Numerical.DOP853, [max_step_s: cap, rel: 1.0e-11]})
    {p, sys, policy}
  end

  defp drag_options("msis", epoch, days, opts) do
    alias Orbital.Astro.{ReferenceData, Environment.NRLMSISE00}
    alias ReferenceData.MsisWeather

    path =
      Path.expand("../../../orbital_astro/test/fixtures/reference_data/synthetic_sw.csv", __DIR__)

    [header, template | _] = File.read!(path) |> String.split("\n", trim: true)
    flux = Keyword.get(opts, :flux, 125)
    ap = if flux >= 150, do: 15, else: 4

    rows =
      for day <- -6..(ceil(days) + 3) do
        template
        |> String.split(",")
        |> Enum.with_index()
        |> Enum.map_join(",", fn {v, i} ->
          cond do
            i == 0 -> Date.to_iso8601(Date.add(~D[2026-01-01], day))
            i in 12..20 -> Integer.to_string(ap)
            i in [24, 25, 27, 28, 29, 30] -> Integer.to_string(flux)
            true -> v
          end
        end)
      end

    {:ok, data} =
      ReferenceData.ingest(:celestrak_sw_csv, Enum.join([header | rows], "\n"),
        source: "fixed solar-activity forecast",
        retrieved_at: ~U[2025-12-01 00:00:00Z]
      )

    {:ok, weather} = MsisWeather.prepare(data)

    [
      atmosphere_provider:
        {NRLMSISE00,
         [
           backend: Keyword.get(opts, :backend, :elixir),
           weather: weather,
           body_frame: {:uniform_rotation, epoch, 0, 7.292115e-5}
         ]}
    ]
  end

  defp drag_options(_, _, _, _), do: []
end
