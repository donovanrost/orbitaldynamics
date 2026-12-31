defmodule Orbital.Astro.Propagators.Numerical.NativeForces do
  @moduledoc false
  alias Orbital.Astro.Environment.{Ephemeris, ExponentialAtmosphereProvider, Shadow}
  alias Orbital.Astro.ForceModels.{AtmosphericDrag, SolarRadiationPressure, ThirdBody}
  alias Orbital.Astro.Propagators.Numerical.Gravity

  # Keep the single-gravity wire and specialization on the common coast path.
  def encode([{Gravity, g}]), do: gravity(g)

  def encode(forces) do
    # Intern only identical data. The Rust plan checks identity collisions and
    # decides whether to prepare all positions before summing the forces.
    with {:ok, requests} <- requests(forces, [], false) do
      handles = Enum.uniq(requests)
      slots = Map.new(Enum.with_index(handles))
      models = Enum.map(forces, &model(&1, slots))

      if length(handles) <= 16 and :scalar not in models,
        do: {:environment, handles, models},
        else: :scalar
    end
  end

  defp requests([], acc, _), do: {:ok, Enum.reverse(acc)}

  defp requests([{ThirdBody, %{scale: :tdb, bodies: bodies}} | rest], acc, srp) do
    handles = Enum.map(bodies, &elem(&1, 0))

    if Enum.all?(handles, &eligible?/1),
      do: requests(rest, Enum.reverse(handles, acc), srp),
      else: :scalar
  end

  defp requests(
         [
           {SolarRadiationPressure, %{scale: :tdb, sun: sun, moon: nil, leap_seconds: nil}} | rest
         ],
         acc,
         false
       ) do
    if eligible?(sun), do: requests(rest, [sun | acc], true), else: :scalar
  end

  defp requests([{Gravity, _} | rest], acc, srp), do: requests(rest, acc, srp)

  defp requests(
         [
           {AtmosphericDrag,
            %{provider: ExponentialAtmosphereProvider, atmosphere: nil, exponential: {_, _, _}}}
           | rest
         ],
         acc,
         srp
       ),
       do: requests(rest, acc, srp)

  defp requests(_, _, _), do: :scalar

  defp eligible?(%Ephemeris{observer: 399, axes: :eci_j2000}), do: true
  defp eligible?(_), do: false

  defp gravity({mu, coefficient}) do
    if safe?(mu) and safe?(coefficient), do: {mu, coefficient}, else: :scalar
  end

  defp gravity(mu), do: if(safe?(mu), do: {mu, nil}, else: :scalar)
  defp safe?(x), do: is_float(x) or (is_integer(x) and abs(x) <= 9_007_199_254_740_992)

  defp model({Gravity, g}, _) do
    case gravity(g) do
      :scalar -> :scalar
      pair -> {:gravity, pair}
    end
  end

  defp model({AtmosphericDrag, p}, _) do
    if Enum.all?(
         [p.radius, p.rotation, p.mass, p.area, p.cd | Tuple.to_list(p.exponential)],
         &safe?/1
       ),
       do: {:drag, {p.exponential, {p.radius, p.rotation}, {p.mass, p.area, p.cd}}},
       else: :scalar
  end

  defp model({ThirdBody, p}, slots) do
    if Enum.all?(p.bodies, fn {_, gm, _} -> safe?(gm) end),
      do:
        {:bodies, Enum.map(p.bodies, fn {h, gm, label} -> {Map.fetch!(slots, h), gm, label} end)},
      else: :scalar
  end

  defp model({SolarRadiationPressure, p}, slots) do
    if Enum.all?(
         [p.reference_pressure_pa, p.cr, p.area_m2, p.mass_kg, p.earth_radius_km],
         &safe?/1
       ),
       do:
         {:pressure,
          {Map.fetch!(slots, p.sun), p.reference_pressure_pa, p.cr, p.area_m2, p.mass_kg,
           p.earth_radius_km, Shadow.sun_radius_km()}},
       else: :scalar
  end
end
