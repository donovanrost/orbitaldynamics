# From each revision's orbital_astro directory run OUTPUT=/tmp/presets-{revision}.etf mix run /absolute/path/to/this/script.
# Compare the two complete deterministic results with cmp /tmp/presets-main.etf /tmp/presets-branch.etf.
alias Orbital.Foundation.{
  CentralBody,
  Frame,
  Epoch,
  StateVector,
  Spacecraft,
  Maneuver.ImpulsiveBurn
}

alias Orbital.Astro.{Scenario, Propagators}
alias Orbital.Astro.Environment.{ExponentialAtmosphereProvider, ConstantEarthRotationProvider}
alias Propagators.{TwoBody, TwoBodyDrag, J2, J2Drag}

defmodule AlternateDensity do
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider, as: Base
  defdelegate capabilities(), to: Base

  def fetch(kind, opts) do
    {limit, opts} = Keyword.pop(opts, :altitude_limit, 10000.0)
    if opts[:altitude_km] > limit, do: {:error, :expired_density}, else: Base.fetch(kind, opts)
  end
end

b = CentralBody.earth()
f = Frame.earth_inertial_j2000()

s =
  StateVector.new!(
    {b.equatorial_radius_km + 400.0, 100.0, 51.0},
    {-0.3, 7.6, 0.81},
    Epoch.new!(12345.125, :tdb),
    f
  )

sc = Spacecraft.new!(:sat, 100.0, area_m2: 4.0, drag_coefficient: 2.2)
scenario = Scenario.new!(:case, sc, s, duration_s: 79.375, output_step_s: 17.125, central_body: b)
burn = ImpulsiveBurn.new!(:burn, Epoch.shift(s.epoch, 17.125), {0.0, 0.001, 0.0}, f)
with_burn = %{scenario | maneuvers: [burn]}

env = %{
  "atmosphere_capability" => ExponentialAtmosphereProvider.capabilities(),
  "earth_rotation_capability" => ConstantEarthRotationProvider.capabilities(),
  "atmosphere_source_revision" => "exp",
  "earth_rotation_source_revision" => "rotation"
}

rows = [
  TwoBody.propagate(with_burn),
  TwoBody.propagate(with_burn, integration: :adaptive_step),
  J2.propagate(with_burn),
  TwoBodyDrag.propagate(with_burn, atmosphere_provider: AlternateDensity),
  J2Drag.propagate(scenario),
  J2Drag.propagate_captured(scenario, env),
  J2.coast(s, b, 27.25, 10.0),
  J2.propagate_into(with_burn, [], &Enum.to_list/1),
  J2Drag.acceleration_components(s, sc, b),
  J2.acceleration_components(s.position_km, b.mu_km3_s2, b.equatorial_radius_km, b.j2),
  J2Drag.propagate(with_burn),
  TwoBody.propagate(with_burn, max_step_s: 0.0)
]

climb = %{scenario | initial_state: %{s | velocity_km_s: {1.0, 7.6, 0.81}}}
provider = {AlternateDensity, [altitude_limit: 430.0]}
dynamic = %{scenario | duration_s: 600.0, initial_state: %{s | velocity_km_s: {14.0, 0.1, 0.1}}}
{:error, {:unsupported_state, :position_km}} = bound_error = J2Drag.propagate(dynamic)

{:error, :expired_density} =
  drag_error = TwoBodyDrag.propagate(climb, atmosphere_provider: provider)

{:error, :expired_density} =
  j2_drag_error =
  J2Drag.propagate(climb, atmosphere_provider: provider, atmosphere_source_revision: "range")

{:ok, custom} =
  TwoBodyDrag.propagate(with_burn,
    atmosphere_provider: {AlternateDensity, [altitude_limit: 950.0]}
  )

rows =
  rows ++
    for(dt <- [1, 10, 30], do: J2.coast(s, b, dt, 10.0)) ++
    [
      Orbital.Astro.ForceModels.AtmosphericDrag.evaluate(s, sc, b,
        atmosphere_provider: {AlternateDensity, [altitude_limit: 950.0]}
      ),
      {:ok, custom},
      bound_error,
      drag_error,
      j2_drag_error
    ]

IO.inspect(Enum.map(rows, fn r -> if is_tuple(r), do: elem(r, 0), else: :map end))
File.write!(System.fetch_env!("OUTPUT"), :erlang.term_to_binary(rows, [:deterministic]))
