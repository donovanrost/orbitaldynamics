defmodule Orbital.Astro.Constellation do
  @moduledoc """
  Resolve Walker and explicit plane designs in Earth J2000. Altitude is the
  time-averaged geocentric radius over one nodal period minus the equatorial
  radius. Phase is elapsed nodal time in degrees. Class indices are zero-based
  in first declared order. Only evidence and slots belong in reports.
  """
  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.Constellation.{Design, ReferenceArc, ShellOrbit}
  alias Orbital.Foundation.Arguments

  def expand!(design, sun, year), do: elem(expand_cached!(design, sun, year, %{}), 0)

  @doc "Expand with a reusable cache keyed by solar year and orbit targets."
  def expand_cached!(design, sun, year, cache) do
    year = Arguments.positive!(year, "solar_year_s")
    resolved = Design.resolve!(design, sun)

    targets =
      for shell <- resolved["shells"], plane <- shell["planes"], uniq: true, do: target(plane)

    indices = targets |> Enum.with_index() |> Map.new()
    slots = ranked!(resolved["shells"], indices)

    {orbits, cache} =
      Enum.map_reduce(targets, cache, fn {h, i}, acc ->
        key = {year, h, i}

        orbit =
          Map.get_lazy(acc, key, fn ->
            ShellOrbit.calibrate!(h, if(i == "sso", do: :sso, else: i), year)
          end)

        {orbit, Map.put(acc, key, orbit)}
      end)

    classes =
      Enum.zip_with(targets, orbits, fn {h, i}, {_, data} ->
        %{"altitude_km" => h, "inclination_deg" => i, "calibration" => data}
      end)

    expansion = %{
      "resolved_design" => resolved,
      "generator" => "circular-j2-v2",
      "subset_order" => "nominal midpoint and spread, omit missing v2"
    }

    evidence =
      Map.merge(expansion, %{
        "expansion_sha256" => Encoding.content_digest(expansion),
        "classes" => classes
      })

    {%{evidence: evidence, slots: slots, orbits: List.to_tuple(orbits)}, cache}
  end

  defp target(p), do: {p["altitude_km"], p["inclination_deg"]}

  @doc "Return a ranked prefix of active slots, preserving nominal plane and slot indices."
  def prefix!(expansion, nil), do: expansion.slots

  def prefix!(expansion, n) when is_integer(n) and n > 0 and n <= length(expansion.slots),
    do: Enum.take(expansion.slots, n)

  def prefix!(_, _), do: raise(ArgumentError, "invalid constellation subset size")

  @doc "Cartesian states and their ordered content digest for a ranked prefix."
  def states(expansion, slots) do
    states =
      for s <- slots,
          do:
            ShellOrbit.member(
              elem(expansion.orbits, s["class"]),
              s["raan_deg"],
              s["nodal_phase_deg"]
            )

    {states, Encoding.content_digest(states)}
  end

  @doc "One propagation arc per class, long enough for every phase delay."
  def arc({grid, data}, span), do: ReferenceArc.arc(elem(grid, 0), span + data["period_s"])

  @doc "Pack globally ranked members with class indices, or just rotations and delays for a single class."
  def pack(expansion, slots, mode) do
    for s <- slots, into: <<>> do
      i = s["class"]
      {_, data} = elem(expansion.orbits, i)
      row = ReferenceArc.member(data, s["raan_deg"], s["nodal_phase_deg"])

      case mode do
        :indexed -> <<i::float, row::binary>>
        :single -> row
      end
    end
  end

  defp ranked!(shells, indices) do
    slots =
      shells
      |> Enum.flat_map(fn shell ->
        id = shell["id"]
        missing = MapSet.new(shell["missing"])
        planes = shell["planes"]
        n = length(planes)
        order = List.to_tuple(spread(n))

        nominal =
          planes
          |> Enum.with_index()
          |> Enum.flat_map(fn {p, j} ->
            phases = List.to_tuple(p["phases_deg"])
            count = tuple_size(phases)
            offset = div(count * j, n)
            class = Map.fetch!(indices, target(p))

            for {s, round} <- Enum.with_index(spread(count)) do
              slot = rem(s + offset, count)

              {{(round + 0.5) / count, elem(order, j)},
               %{
                 "shell" => id,
                 "plane" => j,
                 "slot" => slot,
                 "class" => class,
                 "raan_deg" => p["raan_deg"],
                 "nodal_phase_deg" => elem(phases, slot)
               }}
            end
          end)
          |> Enum.sort_by(&elem(&1, 0))

        total = length(nominal)

        for {{_, s}, k} <- Enum.with_index(nominal),
            not MapSet.member?(missing, [s["plane"], s["slot"]]),
            do: {{(k + 0.5) / total, id}, s}
      end)
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(&elem(&1, 1))

    if slots == [], do: raise(ArgumentError, "no active constellation slots")
    Enum.reduce(slots, %{}, &check_slot!/2)
    slots
  end

  # Two-tolerance bins on the angular torus. Check exact distances in
  # neighbouring bins too, including either side of the zero meridian.
  @bins 180_000_000_000
  @tol 1.0e-9
  defp check_slot!(%{"class" => c, "raan_deg" => x, "nodal_phase_deg" => y}, seen) do
    a = floor(x * 500_000_000)
    b = floor(y * 500_000_000)

    for i <- (a - 1)..(a + 1),
        j <- (b - 1)..(b + 1),
        {u, v} <- Map.get(seen, {c, Integer.mod(i, @bins), Integer.mod(j, @bins)}, []),
        close?(x, u) and close?(y, v),
        do: raise(ArgumentError, "coincident active constellation slots")

    Map.update(seen, {c, Integer.mod(a, @bins), Integer.mod(b, @bins)}, [{x, y}], &[{x, y} | &1])
  end

  defp close?(a, b), do: abs(a - b) <= @tol or 360 - abs(a - b) <= @tol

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
