defmodule Orbital.Astro.Constellation.Design do
  @moduledoc false
  alias Orbital.Astro.OrbitDesign
  alias Orbital.Foundation.Arguments

  def resolve!(%{"shells" => [_ | _] = shells} = design, sun) when is_list(shells) do
    Arguments.fields!(design, ["shells"], "constellation design")
    resolved = Enum.map(shells, &shell!(&1, sun))

    if length(Enum.uniq_by(resolved, & &1["id"])) != length(shells),
      do: raise(ArgumentError, "duplicate shell id")

    %{"shells" => resolved}
  end

  def resolve!(_, _), do: raise(ArgumentError, "expected a nonempty list of shells")

  defp shell!(%{"id" => id} = shell, sun) do
    Arguments.id!(id)
    {missing, shell} = Map.pop(shell, "missing", [])
    planes = planes!(shell, sun)
    counts = List.to_tuple(Enum.map(planes, &length(&1["phases_deg"])))

    unless is_list(missing) and
             Enum.all?(missing, fn
               [p, s]
               when is_integer(p) and is_integer(s) and p >= 0 and p < tuple_size(counts) ->
                 s >= 0 and s < elem(counts, p)

               _ ->
                 false
             end),
           do: raise(ArgumentError, "missing must name valid [plane, slot] pairs")

    if Enum.uniq(missing) != missing, do: raise(ArgumentError, "duplicate missing slot")
    %{"id" => id, "type" => "planes", "planes" => planes, "missing" => Enum.sort(missing)}
  end

  defp shell!(_, _), do: raise(ArgumentError, "expected shell with id")

  defp planes!(%{"type" => "planes", "planes" => [_ | _] = planes} = shell, sun)
       when is_list(planes) do
    {defaults, fields} = Map.split(shell, ~w(altitude_km inclination_deg))
    Arguments.fields!(fields, ~w(type id planes), "planes shell")

    Enum.each(defaults, fn
      {"altitude_km", h} -> altitude!(h)
      {"inclination_deg", i} -> target!(i)
    end)

    Enum.map(planes, fn
      plane when is_map(plane) ->
        {targets, spec} = Map.split(Map.merge(defaults, plane), ~w(altitude_km inclination_deg))
        {node, slots} = Map.split(spec, ~w(raan_deg ltan_h))

        explicit(
          altitude!(targets["altitude_km"]),
          target!(targets["inclination_deg"]),
          node!(node, sun),
          phases!(slots)
        )

      _ ->
        raise ArgumentError, "expected plane map"
    end)
  end

  defp planes!(%{"type" => type} = shell, _) when type in ["walker_delta", "walker_star"] do
    Arguments.fields!(
      shell,
      ~w(type id altitude_km inclination_deg total planes phasing raan_deg phase_deg),
      "Walker shell"
    )

    {t, p, f} = {shell["total"], shell["planes"], shell["phasing"]}

    unless is_integer(t) and t in 1..6000 and is_integer(p) and p in 1..t and rem(t, p) == 0 and
             is_integer(f) and f >= 0 and f < p, do: raise(ArgumentError, "invalid Walker t/p/f")

    h = altitude!(shell["altitude_km"])
    i = inclination!(shell["inclination_deg"])
    span = if type == "walker_delta", do: 360, else: 180
    node = angle!(shell["raan_deg"])
    phase = angle!(shell["phase_deg"])

    for j <- 0..(p - 1) do
      explicit(
        h,
        i,
        OrbitDesign.wrap_deg(node + j * span / p),
        uniform(div(t, p), OrbitDesign.wrap_deg(phase + j * f * 360 / t))
      )
    end
  end

  defp planes!(_, _),
    do: raise(ArgumentError, "expected Walker delta, Walker star or nonempty planes shell")

  defp explicit(h, i, node, phases),
    do: %{"altitude_km" => h, "inclination_deg" => i, "raan_deg" => node, "phases_deg" => phases}

  defp altitude!(h), do: Arguments.number!(h, "altitude_km", 150, 2000)
  defp target!("sso"), do: "sso"
  defp target!(i), do: inclination!(i)

  defp inclination!(i) do
    i = Arguments.number!(i, "inclination_deg", 0, 180)
    if i in [0.0, 180.0], do: raise(ArgumentError, "inclination_deg requires an ascending node")
    i
  end

  defp node!(%{"raan_deg" => r} = n, _) when map_size(n) == 1, do: angle!(r)

  defp node!(%{"ltan_h" => h} = n, sun) when map_size(n) == 1 and h < 24,
    do: OrbitDesign.raan_deg!(sun, h)

  defp node!(_, _), do: raise(ArgumentError, "expected exactly one raan_deg or ltan_h in [0,24)")

  defp angle!(a) do
    value = Arguments.number!(a, "angle_deg", 0, 360)
    if value == 360, do: raise(ArgumentError, "angle_deg must be below 360")
    value
  end

  defp uniform(count, phase),
    do: for(s <- 0..(count - 1), do: OrbitDesign.wrap_deg(phase + s * 360 / count))

  defp phases!(%{"count" => n, "phase_deg" => a} = m)
       when map_size(m) == 2 and is_integer(n) and n in 1..6000, do: uniform(n, angle!(a))

  defp phases!(%{"phases_deg" => [first | _] = xs} = m)
       when map_size(m) == 1 and is_list(xs) and length(xs) <= 6000 do
    start = angle!(first)

    {angles, _} =
      Enum.map_reduce(xs, -1.0, fn x, last ->
        a = angle!(x)
        offset = OrbitDesign.wrap_deg(a - start)
        if offset <= last, do: raise(ArgumentError, "phases_deg must be in strict cyclic order")
        {a, offset}
      end)

    angles
  end

  defp phases!(_),
    do:
      raise(
        ArgumentError,
        "expected count and phase_deg or phases_deg (1..6000 slots), without extra fields"
      )
end
