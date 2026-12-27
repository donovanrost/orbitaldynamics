defmodule Orbital.Coverage.Source do
  @moduledoc false
  alias Orbital.Astro.Constellation
  alias Orbital.Astro.Constellation.ReferenceArc
  alias Orbital.Astro.Environment.{AnalyticSun, EphemerisTime}
  alias Orbital.Astro.EarthOrientation.Timeline
  alias Orbital.Astro.FrameTransform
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
      for start <- 0..n//4096, into: <<>> do
        times =
          for k <- start..min(start + 4095, n), into: <<>> do
            e = Epoch.new!(t + 10 * k, :utc)
            <<e.seconds::signed-native-64, e.femtoseconds::signed-native-64>>
          end

        {:ok, matrices} =
          FrameTransform.rotations(
            {:utc, times},
            Frame.earth_inertial_j2000(),
            Frame.itrf(),
            timeline
          )

        for <<row::binary-size(72) <- matrices>>, reduce: {<<>>, start} do
          {bytes, k} ->
            matrix = for <<x::float-native <- row>>, into: <<>>, do: <<x::float>>

            {<<bytes::binary, matrix::binary, pack(Tuple.to_list(sun(t + 10 * k)))::binary>>,
             k + 1}
        end
        |> elem(0)
      end
    else
      _ -> raise ArgumentError, "unsupported UTC span"
    end
  end

  def fleet(%{"shells" => [_ | _]} = design, o) do
    expansion = Constellation.expand!(design, sun(o.epoch_s), 365.2422 * 86400)
    slots = Constellation.prefix!(expansion, o.size)
    {states, digest} = Constellation.states(expansion, slots)

    fleet =
      for {i, group} <- Enum.group_by(slots, & &1["class"]) do
        {Constellation.arc(elem(expansion.orbits, i), o.duration_s),
         Constellation.pack(expansion, group, :single)}
      end

    {fleet, length(states), digest, expansion.evidence}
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

    {fleet, length(states), Orbital.Artifact.Encoding.content_digest(states), %{}}
  end

  def fleet(_, _),
    do: raise(ArgumentError, "expected constellation design or nonempty state list without size")
end
