defmodule Orbital.Astro.Environment.MsisAtmosphere do
  @moduledoc false
  @behaviour Orbital.Astro.Environment.Atmosphere
  alias Orbital.Astro.Environment.NRLMSISE00
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Astro.ReferenceData.MsisWeather
  alias Orbital.Foundation.Ellipsoid

  @impl true
  def prepare_inputs(opts) do
    with true <- Keyword.keys(opts) -- [:weather, :backend] == [],
         {:ok, kernel} <- kernel(Keyword.get(opts, :backend, :elixir)),
         %MsisWeather{} = weather <- opts[:weather] do
      {:ok, {weather, kernel},
       %{
         model: :nrlmsise00,
         source: "NRL",
         revision: "2002-02-01",
         backend: Keyword.get(opts, :backend, :elixir),
         weather: weather.identity,
         time_varying_indices: is_nil(weather.constant),
         convention: :gtd7d_apparent_local_solar_time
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

  @impl true
  def next_change({%{constant: c}, _}, _, _) when not is_nil(c), do: nil

  def next_change({%{table: :profile} = p, _}, t, limit), do: MsisWeather.next_knot(p, t, limit)

  def next_change(_, t, limit) do
    slot = Integer.floor_div(floor(t) + 43200, 10800)
    edge = slot * 10800 - 43200

    cond do
      limit > t and edge + 10800 <= limit -> edge + 10800
      limit < t and edge < t and edge >= limit -> edge
      limit < t and edge == t and edge - 10800 >= limit -> edge - 10800
      true -> nil
    end
  end

  @impl true
  def validate_inputs({weather, _}, a, b), do: MsisWeather.validate_span(weather, a, b)
  @impl true
  def stage_inputs({weather, kernel}, seconds) do
    with {:ok, indices} <- MsisWeather.model_inputs(weather, seconds) do
      day = Integer.floor_div(floor(seconds) + 43200, 86400)

      {:ok,
       {Date.day_of_year(Date.add(~D[2000-01-01], day)), seconds - (day * 86400 - 43200), indices,
        kernel}}
    end
  end

  @impl true
  def partials_method,
    do: %{
      density_gradient: :terrestrial_branchwise_central_difference,
      step_km: 0.001,
      storm_arc_relative_stm_residual: 3.26e-6,
      vertical_only_relative_stm_residual: 1.96e-3,
      crossing_time_sensitivity: :omitted
    }

  @impl true
  def evaluate({weather, _}, stage, r) do
    with {:ok, z, product} <- sample(stage, r, :product) do
      quality = MsisWeather.exposure(weather, stage.utc, stage.utc) |> Map.keys() |> Enum.sort()

      {:ok, z,
       Map.merge(product, %{"inputs" => elem(stage.inputs, 2), "input_quality" => quality})}
    end
  end

  @impl true
  def density(stage, r), do: sample(stage, r, :density)

  defp sample(stage, r, mode) do
    fixed_sample(stage, Matrix.rotate(stage.to_fixed, r), mode)
  end

  @impl true
  def density_gradient(stage, r) do
    rotation = stage.to_fixed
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

  defp fixed_sample(_, {x, y, z}, _) when x == 0 and y == 0 and z == 0,
    do: {:error, :undefined_geodetic_position}

  defp fixed_sample(%{sun_fixed: nil}, _, _), do: {:error, :missing_atmosphere_sun}

  defp fixed_sample(
         %{inputs: {day, sec, {f, c, ap}, kernel}, sun_fixed: {sx, sy, _}},
         {x, y, _} = fixed,
         mode
       ) do
    {lat, lon, z} = Ellipsoid.from_cartesian(Ellipsoid.wgs84(), fixed)

    domain_height =
      case mode do
        {:probe, nominal} -> nominal
        _ -> z
      end

    if domain_height >= 0 do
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
