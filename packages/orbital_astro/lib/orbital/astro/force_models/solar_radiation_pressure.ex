defmodule Orbital.Astro.ForceModels.SolarRadiationPressure do
  @moduledoc """
  Cannonball SRP with finite Sun, spherical Earth and optional prepared Moon.
  Provide position handles as `:sun` and `:moon`. Override `:reference_pressure`
  with a {pressure_in_pa, source_label} pair. Spacecraft area is in m².
  """
  @behaviour Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.Environment.{SolarGeometry, Shadow}
  alias Orbital.Foundation.{Arguments, Vector3}
  @cr :solar_radiation_pressure_coefficient
  @au 149_597_870.7
  @pressure {1361 / 299_792_458,
             "IAU 2015 B3 nominal total solar irradiance / exact speed of light"}

  def id, do: "solar_radiation_pressure"

  @impl true
  def reference_mass_kg(p), do: p.mass_kg

  @impl true
  def prepare(opts, %{
        initial_state: state,
        duration_s: duration,
        central_body: body,
        spacecraft: sc
      })
      when is_list(opts) do
    with true <-
           Keyword.keyword?(opts) and
             Keyword.keys(opts) -- [:sun, :moon, :reference_pressure] == [],
         {pressure, label} when is_binary(label) <-
           Keyword.get(opts, :reference_pressure, @pressure),
         true <- Arguments.finite_number?(pressure) and pressure > 0 and String.trim(label) != "",
         area = sc.solar_radiation_pressure_area_m2,
         cr = sc.solar_radiation_pressure_coefficient,
         mass = sc.dry_mass_kg + sc.propellant_mass_kg,
         true <-
           Enum.all?([area, cr, mass], &(Arguments.finite_number?(&1) and &1 >= 0)) and mass > 0,
         {:ok, geometry} <-
           SolarGeometry.prepare(
             opts,
             body,
             state,
             Orbital.Foundation.Epoch.to_seconds(state.epoch) + duration
           ) do
      {:ok,
       Map.merge(geometry, %{
         cr: cr,
         area_m2: area,
         mass_kg: mass,
         reference_pressure_pa: pressure,
         pressure_source: label,
         factor: pressure * area / mass * @au * @au / 1000
       })}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_solar_radiation_pressure_configuration}
    end
  end

  def prepare(_, _), do: {:error, :invalid_solar_radiation_pressure_configuration}

  @impl true
  defdelegate validate_span(p, start, stop), to: SolarGeometry
  @impl true
  def position_handles(p), do: Enum.map(SolarGeometry.handles(p), &{p.scale, &1})
  @impl true
  def bind_positions(p, [sun]), do: Map.put(p, :sun_slot, sun)
  def bind_positions(p, [sun, moon]), do: Map.merge(p, %{sun_slot: sun, moon_slot: moon})

  @impl true
  def binding(p),
    do:
      SolarGeometry.binding(p)
      |> Map.merge(
        Map.take(p, [:cr, :area_m2, :mass_kg, :reference_pressure_pa, :pressure_source])
      )
      |> Map.put(:au_km, @au)

  @impl true
  def describe(p),
    do:
      Map.merge(__MODULE__.binding(p), %{
        model: :cannonball_solar_radiation_pressure,
        position_only: true,
        estimable_parameters: [@cr],
        shadow: :uniform_apparent_discs,
        switching_limit: :grazing_outer_contacts_may_fall_between_step_endpoints,
        switching_surfaces: :outer_umbra_antumbra,
        fixed_step_contact_handling: :sampled_at_rk_stages,
        mutual_shadow_gradient: %{method: :central_difference, step_km: 1.0e-4}
      })

  @impl true
  def switching_margins(p, t, r) do
    with {:ok, sun, bodies} <- SolarGeometry.positions(p, t, nil) do
      Enum.reduce_while(bodies, {:ok, []}, fn body, {:ok, acc} ->
        case Shadow.contact_margins(r, sun, body) do
          {:ok, margins} -> {:cont, {:ok, [margins | acc]}}
          error -> {:halt, error}
        end
      end)
    end
  end

  @impl true
  def acceleration(p, t, r, _, stage) do
    with {:ok, sun, bodies} <- SolarGeometry.positions(p, t, stage),
         {nu, _} when is_number(nu) <- Shadow.lighting(r, sun, bodies) do
      d = Vector3.subtract(r, sun)
      dist = Vector3.norm(d)
      Vector3.scale(d, p.factor * p.cr * nu / (dist * dist * dist))
    end
  end

  @impl true
  def prepare_partials(p, _policy),
    do:
      {:ok, p,
       %{
         single_occulter: :analytic,
         mutual_shadow: :central_difference,
         step_km: 1.0e-4,
         benchmark_gradient_difference_per_km: 1.11e-12
       }}

  @impl true
  def partials(p, t, r, _, stage, params) when params in [[], [@cr]] do
    with {:ok, sun, bodies} <- SolarGeometry.positions(p, t, stage),
         {nu, g} when is_number(nu) <- Shadow.lighting(r, sun, bodies, true) do
      d = Vector3.subtract(r, sun)
      dist2 = Vector3.dot(d, d)
      k = p.factor / (dist2 * :math.sqrt(dist2))
      per_cr = Vector3.scale(d, k * nu)

      matrix =
        for i <- 0..2, j <- 0..2 do
          radial = if(i == j, do: 1.0, else: 0.0) - 3 * elem(d, i) * elem(d, j) / dist2
          k * p.cr * (nu * radial + elem(d, i) * elem(g, j))
        end

      {Vector3.scale(per_cr, p.cr), List.to_tuple(matrix), nil,
       if(params == [], do: [], else: [per_cr])}
    end
  end
end
