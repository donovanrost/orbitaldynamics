defmodule Orbital.Astro.Environment.MsisAtmosphere do
  @moduledoc false
  alias Orbital.Astro.Environment.{
    AnalyticSun,
    BodyFrame,
    Ephemeris,
    EphemerisTime,
    NRLMSISE00,
    StagePositions
  }

  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Astro.ReferenceData.MsisWeather
  alias Orbital.Foundation.{Ellipsoid, Epoch, Vector3}

  def prepare(opts, epoch) do
    with true <-
           Keyword.keyword?(opts) and
             Keyword.keys(opts) --
               [:weather, :body_frame, :sun, :backend, :restart_at_weather_changes] ==
               [],
         {:ok, kernel} <- kernel(Keyword.get(opts, :backend, :elixir)),
         restart when is_boolean(restart) <- Keyword.get(opts, :restart_at_weather_changes, true),
         %MsisWeather{} = weather <- opts[:weather],
         %{axes: :eci_j2000, target: 10, observer: 399} = sun
         when is_struct(sun, AnalyticSun) or is_struct(sun, Ephemeris) <-
           Keyword.get(opts, :sun, %AnalyticSun{}),
         {:ok, orientation, description} <-
           BodyFrame.prepare(Keyword.get(opts, :body_frame, {:iers, Timeline.nominal()}), epoch) do
      {:ok,
       %{
         kernel: kernel,
         weather: weather,
         restart: restart,
         orientation: orientation,
         sun: sun,
         sun_slot: sun,
         epoch: epoch,
         description: %{
           model: :nrlmsise00,
           backend: Keyword.get(opts, :backend, :elixir),
           convention: :gtd7d_apparent_local_solar_time,
           weather: weather.identity,
           restart_at_weather_changes: restart,
           orientation: description,
           sun: sun.identity
         }
       }}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_nrlmsise00_configuration}
    end
  end

  defp kernel(:elixir), do: {:ok, NRLMSISE00}

  defp kernel(:native) do
    if NRLMSISE00.Native.available?(),
      do: {:ok, NRLMSISE00.Native},
      else: {:error, :msis_native_unavailable}
  end

  defp kernel(_), do: {:error, :invalid_msis_backend}

  def next_break(p, t, limit) do
    with {:ok, u} <- utc(p, t),
         slot = Integer.floor_div(floor(u) + 43200, 10800) + 1,
         {:ok, e} <- Epoch.convert(Epoch.new!(slot * 10800 - 43200, :utc), p.epoch.scale),
         b = e.seconds_since_j2000,
         true <- b > t and b <= limit do
      b
    else
      _ -> nil
    end
  end

  def validate_span(p, a, b) do
    with :ok <- EphemerisTime.continuous_span(p.epoch.scale, a, b),
         lo when is_number(lo) <- EphemerisTime.tdb(a, p.epoch.scale),
         hi when is_number(hi) <- EphemerisTime.tdb(b, p.epoch.scale),
         true <- min(lo, hi) >= p.sun.lo and max(lo, hi) <= p.sun.hi,
         {:ok, _} <- BodyFrame.at(p.orientation, a, nil),
         {:ok, _} <- BodyFrame.at(p.orientation, b, nil),
         {:ok, start} <- utc(p, a),
         {:ok, stop} <- utc(p, b) do
      MsisWeather.validate_span(p.weather, start, stop)
    else
      false -> {:error, :outside_sun_coverage}
      {:error, _} = e -> e
    end
  end

  def stage(p, t, shared) do
    with {:ok, seconds} <- utc(p, t),
         {:ok, indices} <- MsisWeather.model_inputs(p.weather, seconds),
         tdb when is_number(tdb) or tdb == :prepared <-
           StagePositions.time(t, p.epoch.scale, shared),
         {_, _, _} = sun <- StagePositions.position(p.sun_slot, tdb, shared),
         {:ok, {rotation, pole, rate}} <- BodyFrame.at(p.orientation, t, shared) do
      day = Integer.floor_div(floor(seconds) + 43200, 86400)
      sec = seconds - (day * 86_400 - 43_200)
      date = Date.add(~D[2000-01-01], day)

      {:ok,
       {Date.day_of_year(date), sec, indices, rotation, Matrix.rotate(rotation, sun),
        Vector3.scale(pole, rate), seconds, p.kernel}}
    end
  end

  defp utc(p, t) do
    with {:ok, e} <- Epoch.convert(%{p.epoch | seconds_since_j2000: t}, :utc),
         do: {:ok, e.seconds_since_j2000}
  end

  def evaluate(stage, r), do: sample(stage, r, :product)
  def density(stage, r), do: sample(stage, r, :density)

  defp sample(stage, r, mode) do
    fixed_sample(stage, Matrix.rotate(elem(stage, 3), r), mode)
  end

  def density_gradient(stage, r) do
    rotation = elem(stage, 3)
    fixed = Matrix.rotate(rotation, r)
    {_, _, nominal} = Ellipsoid.from_cartesian(Ellipsoid.wgs84(), fixed)
    step = 0.001

    Enum.reduce_while(0..2, {:ok, {0, 0, 0}}, fn i, {:ok, g} ->
      coordinate = elem(fixed, i)

      with plus when is_number(plus) <-
             fixed_sample(stage, put_elem(fixed, i, coordinate + step), {:probe, nominal}),
           minus when is_number(minus) <-
             fixed_sample(stage, put_elem(fixed, i, coordinate - step), {:probe, nominal}) do
        {:cont, {:ok, put_elem(g, i, (plus - minus) / (2 * step))}}
      else
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, gradient} -> {:ok, Matrix.rotate(Matrix.transpose(rotation), gradient)}
      error -> error
    end
  end

  defp fixed_sample({day, sec, {f, c, ap}, _, {sx, sy, _}, _, _, kernel}, {x, y, _} = fixed, mode) do
    {lat, lon, z} = Ellipsoid.from_cartesian(Ellipsoid.wgs84(), fixed)

    if z >= 0 and z <= 1000 do
      lst =
        if (x == 0 and y == 0) or (sx == 0 and sy == 0),
          do: 12.0,
          else: 12 + :math.atan2(sx * y - sy * x, sx * x + sy * y) * 12 / :math.pi()

      case mode do
        :density ->
          kernel.density(day, sec, z, lat, lon, lst, c, f, ap, z)

        {:probe, nominal} ->
          kernel.density(day, sec, z, lat, lon, lst, c, f, ap, nominal)

        :product ->
          with %{} = value <- NRLMSISE00.evaluate(day, sec, z, lat, lon, lst, c, f, ap),
               do: {:ok, z, value}
      end
    else
      {:error, {:outside_atmosphere_altitude, z}}
    end
  end
end
