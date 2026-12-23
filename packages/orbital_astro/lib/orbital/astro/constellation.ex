defmodule Orbital.Astro.Constellation do
  @moduledoc """
  Expand circular Walker and local-solar-time designs in the Earth J2000 frame.
  Altitude is the time-averaged geocentric radius over one nodal period minus
  the equatorial radius. Phase is elapsed nodal time in degrees.
  """
  alias Orbital.Astro.{Constellation.ShellOrbit, OrbitDesign}
  alias Orbital.Foundation.Arguments

  def expand!(%{"shells" => shells} = design, size, sun, year)
      when is_list(shells) and shells != [] do
    {slots, orbits} = ranked!(design, sun, year, size)

    members =
      slots
      |> Enum.take(size)
      |> Enum.map(fn {_, shell, plane, slot, node, phase} ->
        %{
          "shell" => shell,
          "plane" => plane,
          "slot" => slot,
          "raan_deg" => node,
          "nodal_phase_deg" => phase,
          "initial_state" => ShellOrbit.member(Map.fetch!(orbits, shell), node, phase)
        }
      end)

    {members, Map.new(orbits, fn {id, {_, data}} -> {id, data} end)}
  end

  @doc "Return ranked slots and calibrated shell orbits without materializing member states."
  def ranked!(design, sun, year), do: ranked!(design, sun, year, :all)

  defp ranked!(%{"shells" => shells} = design, sun, year, size)
       when is_list(shells) and shells != [] do
    Arguments.fields!(design, ~w(shells), "constellation design")
    year = Arguments.positive!(year, "solar_year_s")

    shells =
      Enum.map(shells, fn shell ->
        id = Arguments.id!(shell["id"])
        altitude = Arguments.number!(shell["altitude_km"], "altitude_km", 150, 2000)
        {inclination, planes} = planes(shell, sun)
        {id, altitude, inclination, planes}
      end)

    total = Enum.sum(for {_, _, _, planes} <- shells, {_, count, _} <- planes, do: count)

    unless size == :all or (is_integer(size) and size in 1..total),
      do: raise(ArgumentError, "invalid constellation subset size")

    if length(Enum.uniq_by(shells, &elem(&1, 0))) != length(shells),
      do: raise(ArgumentError, "duplicate shell id")

    rows =
      Enum.map(shells, fn {id, altitude, inclination, planes} ->
        {id, ShellOrbit.calibrate!(altitude, inclination, year), order_planes(planes)}
      end)

    members =
      rows
      |> Enum.flat_map(fn {shell, _, slots} ->
        count = length(slots)

        slots
        |> Enum.with_index()
        |> Enum.map(fn {{plane, slot, node, phase}, index} ->
          {(index + 0.5) / count, shell, plane, slot, node, phase}
        end)
      end)
      |> Enum.sort_by(fn {rank, shell, _, _, _, _} -> {rank, shell} end)

    {members, Map.new(rows, fn {id, orbit, _} -> {id, orbit} end)}
  end

  defp planes(%{"type" => "sso", "planes" => planes} = shell, sun)
       when is_list(planes) and planes != [] do
    Arguments.fields!(shell, ~w(type id altitude_km planes), "SSO shell")

    {:sso,
     Enum.map(planes, fn plane ->
       Arguments.fields!(plane, ~w(count phase_deg ltan_h), "SSO plane")
       count = plane["count"]

       unless is_integer(count) and count in 1..6000,
         do: raise(ArgumentError, "invalid plane occupancy")

       {OrbitDesign.raan_deg!(sun, plane["ltan_h"]), count, angle!(plane["phase_deg"])}
     end)}
  end

  defp planes(%{"type" => type, "total" => t, "planes" => p, "phasing" => f} = shell, _)
       when type in ["walker_delta", "walker_star"] do
    Arguments.fields!(
      shell,
      ~w(type id altitude_km inclination_deg total planes phasing raan_deg phase_deg),
      "Walker shell"
    )

    unless is_integer(t) and t in 1..6000 and is_integer(p) and p in 1..t and rem(t, p) == 0 and
             is_integer(f) and f >= 0 and f < p, do: raise(ArgumentError, "invalid Walker t/p/f")

    inc = Arguments.number!(shell["inclination_deg"], "inclination_deg", 0, 180)
    if inc in [0.0, 180.0], do: raise(ArgumentError, "Walker orbit requires an ascending node")
    span = if type == "walker_delta", do: 360, else: 180
    node = angle!(shell["raan_deg"])
    phase = angle!(shell["phase_deg"])

    {inc,
     for(
       j <- 0..(p - 1),
       do: {wrap(node + j * span / p), div(t, p), wrap(phase + j * f * 360 / t)}
     )}
  end

  defp planes(_, _),
    do: raise(ArgumentError, "expected a Walker delta, Walker star or SSO plane set")

  defp angle!(deg), do: Arguments.number!(deg, "angle_deg", 0, 360)
  defp wrap(deg), do: deg - 360 * :math.floor(deg / 360)

  defp order_planes(planes) do
    n = length(planes)
    order = List.to_tuple(spread(n))

    planes
    |> Enum.with_index()
    |> Enum.flat_map(fn {{node, count, phase}, plane} ->
      offset = floor(count * plane / n)

      plane_rank = elem(order, plane)

      spread(count)
      |> Enum.with_index()
      |> Enum.map(fn {s, round} ->
        slot = rem(s + offset, count)

        {{(round + 0.5) / count, plane_rank},
         {plane, slot, node, wrap(phase + slot * 360 / count)}}
      end)
    end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  defp spread(n) do
    width = n |> Integer.digits(2) |> length()

    Enum.sort_by(0..(n - 1), fn i ->
      bits = Integer.digits(i, 2)

      bits
      |> Enum.reverse()
      |> Integer.undigits(2)
      |> Bitwise.bsl(width - length(bits))
    end)
  end
end
