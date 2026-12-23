defmodule Orbital.Coverage.Source do
  @moduledoc false
  alias Orbital.Astro.Constellation
  alias Orbital.Astro.Constellation.{ReferenceArc, ShellOrbit}
  alias Orbital.Astro.Environment.{AnalyticSun, EphemerisTime}
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Foundation.{Epoch, Frame, StateVector, CentralBody, OrbitElements, Arguments}
  def pack(xs), do: for(x <- xs, into: <<>>, do: <<x::float>>)

  def sun(t) do
    case AnalyticSun.geometry(Epoch.new!(t, :utc), :earth, :eci_j2000) do
      {:ok, v, _} -> v
      _ -> raise ArgumentError, "epoch outside Sun or UTC coverage"
    end
  end

  def frames(t, duration) do
    n = floor(duration / 10) + 1

    with :ok <- EphemerisTime.continuous_span(:utc, t, t + duration),
         {:ok, timeline} <-
           Timeline.prepare(:nominal, Epoch.new!(t, :utc), Epoch.new!(t + 10 * n, :utc)) do
      for k <- 0..n, into: <<>> do
        time = t + 10 * k

        {:ok, r} =
          Timeline.rotation_at(timeline, Epoch.new!(time, :utc), Frame.earth_inertial_j2000())

        {a, b, c} = Matrix.multiply(r.from_tirs, r.to_tirs)
        pack(Enum.flat_map([a, b, c, sun(time)], &Tuple.to_list/1))
      end
    else
      _ -> raise ArgumentError, "unsupported UTC span"
    end
  end

  def fleet(%{"shells" => [_ | _]} = design, o) do
    {slots, orbits} = Constellation.ranked!(design, sun(o.epoch_s), 365.2422 * 86400)
    size = if is_nil(o.size), do: length(slots), else: o.size
    unless is_integer(size) and size in 1..length(slots), do: raise(ArgumentError, "invalid size")
    slots = Enum.take(slots, size)

    states =
      for {_, id, _, _, node, phase} <- slots,
          do: ShellOrbit.member(Map.fetch!(orbits, id), node, phase)

    fleet =
      for {id, group} <- Enum.group_by(slots, &elem(&1, 1)) do
        {grid, data} = Map.fetch!(orbits, id)
        arc = ReferenceArc.arc(elem(grid, 0), o.duration_s + data["period_s"])

        members =
          for {_, _, _, _, node, phase} <- group,
              into: <<>>,
              do: ReferenceArc.member(data, node, phase)

        {arc, members}
      end

    {fleet, states}
  end

  def fleet([_ | _] = states, %{size: nil} = o) do
    body = CentralBody.earth()

    fleet =
      for row <- states do
        Arguments.fields!(row, ~w(position_km velocity_km_s), "state")

        unless is_list(row["position_km"]) and is_list(row["velocity_km_s"]),
          do: raise(ArgumentError, "state components must be JSON arrays")

        s =
          StateVector.new!(
            Arguments.vector!(row["position_km"], "position"),
            Arguments.vector!(row["velocity_km_s"], "velocity"),
            Epoch.new!(o.epoch_s, :utc),
            Frame.earth_inertial_j2000()
          )

        el = OrbitElements.from_state!(s, body)

        unless el.orbit_class == :elliptic and
                 el.perigee_radius_km >= body.equatorial_radius_km + 150 and
                 el.apogee_radius_km <= 50000,
               do:
                 raise(
                   ArgumentError,
                   "expected closed orbit with perigee altitude >= 150 km and apogee radius <= 50000 km"
                 )

        {ReferenceArc.arc(s, o.duration_s), pack([0, 1, 0])}
      end

    {fleet, states}
  end

  def fleet(_, _),
    do: raise(ArgumentError, "expected constellation design or nonempty state list without size")
end
