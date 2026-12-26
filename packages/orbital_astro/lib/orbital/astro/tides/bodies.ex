defmodule Orbital.Astro.Tides.Bodies do
  @moduledoc """
  Sample Earth-centred geometric Sun and Moon ephemeris states in ITRF (km, km/s).
  The prepared transform maps ITRF into GCRF or EME2000 at the sample epoch.
  """
  alias Orbital.Astro.{EarthOrientation, Environment.Ephemeris, FrameTransform.Prepared}
  alias Orbital.Foundation.{Epoch, Frame}

  def validate(%{
        sun: %Ephemeris{target: 10, observer: 399, outputs: :state},
        moon: %Ephemeris{target: 301, observer: 399, outputs: :state}
      }),
      do: :ok

  def validate(_), do: {:error, :geocentric_sun_moon_states_required}

  def sample(sources, tr, frame, opts \\ []) do
    with :ok <- validate(sources),
         {:ok, tdb} <- Epoch.convert(tr.tt, :tdb, opts),
         t = Epoch.to_seconds(tdb),
         {:ok, sun} <- state(sources.sun, t, tr, frame),
         {:ok, moon} <- state(sources.moon, t, tr, frame),
         do: {:ok, {sun, moon}}
  end

  defp state(source, t, tr, frame) do
    case Ephemeris.state(source, t) do
      {:error, _} = e ->
        e

      {p, v} ->
        {r, u} =
          cond do
            source.axes == :icrf and frame == Frame.earth_inertial_j2000() ->
              EarthOrientation.state(EarthOrientation.frame_bias(), p, v, :forward)

            source.axes == :eci_j2000 and frame == Frame.gcrf() ->
              EarthOrientation.state(EarthOrientation.frame_bias(), p, v, :inverse)

            true ->
              {p, v}
          end

        {:ok, Prepared.unapply(tr, r, u)}
    end
  end
end
