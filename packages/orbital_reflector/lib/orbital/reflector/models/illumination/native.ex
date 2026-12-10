defmodule Orbital.Reflector.Models.Illumination.Native do
  @moduledoc """
  Optional CPU kernel for bounded illumination scans. Load the compiled cdylib
  using its absolute path without the platform extension before starting workers.
  The Elixir wrapper checks frame, epoch, radius and environment coverage before
  handing the kernel big-endian f64 positions, Sun directions in terrestrial coordinates.
  """
  alias Orbital.Astro.SphericalScene

  alias __MODULE__.{KernelV3, KernelV4}

  def load!(path, options \\ []) do
    points = Keyword.get(options, :point_backend, :native)
    unless points in [:native, :elixir], do: raise(ArgumentError, "invalid point backend")

    kernel =
      case KernelV4.load(path) do
        :ok ->
          KernelV4

        {:error, {:bad_lib, _}} ->
          :ok = KernelV3.load(path)
          KernelV3
      end

    expected = if kernel == KernelV4, do: 4, else: 3
    ^expected = kernel.abi_version()
    :persistent_term.put({__MODULE__, :kernel}, kernel)

    if Keyword.get(options, :combine_workers, false) do
      Orbital.Reflector.Models.Illumination.Batch.start()

      if expected == 4,
        do:
          Orbital.Reflector.Models.Illumination.Batch.start(
            Orbital.Reflector.Models.Illumination.Batch.Indexed
          )
    end

    :persistent_term.put(
      {__MODULE__, :point_backend},
      if(points == :elixir, do: :elixir, else: {:native, expected})
    )

    :persistent_term.put({__MODULE__, :loaded}, true)
  end

  def point_backend, do: :persistent_term.get({__MODULE__, :point_backend}, :elixir)
  def available, do: :persistent_term.get({__MODULE__, :loaded}, false)
  defp kernel, do: :persistent_term.get({__MODULE__, :kernel}, KernelV3)
  def abi_version, do: kernel().abi_version()

  @doc """
  Classifies one fixed J2 anchor interval against packed zero-altitude sites.
  Used by the shadow benchmark. All inputs are big-endian float64 values.

  The block contains inertial position, velocity, endpoint position, midpoint
  unit Sun vector, midpoint Earth angle, duration, Earth and Sun angular speed
  bounds, exterior acceleration bound, body radius, tracking lookback, and a
  position error bound for the preceding lookback (negative when unavailable).
  Units are km, s and radians. Each site contains its Earth-fixed unit normal,
  beam diameter in metres per km of range, minimum sine of elevation, maximum
  sine of solar elevation, minimum incidence cosine, mirror dimension and
  target diameter in metres, minimum irradiance, maximum reflected power,
  maximum tracking rate in degrees per second, and the ITRF site origin in km.

  Each site returns a byte count followed by three-byte runs. A run contains
  its exclusive ending tick (sixteenths of this anchor), classification and
  limiting constraint. Code 0 excludes the run, 2 needs fine evaluation, and
  3 certifies its interior. Code 1 certifies only the portion at or after the
  anchor start plus lookback. The final run includes the stored right endpoint.
  """
  def classify_interval(block, sites), do: kernel().classify_interval(block, sites)
  def evaluate(packed, site), do: kernel().evaluate(packed, site)

  def states(states, session) do
    Enum.reduce_while(states, {:ok, []}, fn state, {:ok, acc} ->
      case SphericalScene.environment_at(session.scene, state) do
        {:ok, env} ->
          {x, y, z} = SphericalScene.fixed(env, state.position_km)
          {sx, sy, sz} = SphericalScene.fixed(env, env.sun_direction)

          row =
            <<x::float-64, y::float-64, z::float-64, sx::float-64, sy::float-64, sz::float-64>>

          {:cont, {:ok, [{row, env} | acc]}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, rows} ->
        {packed, environments} = rows |> Enum.reverse() |> Enum.unzip()

        {{ux, uy, uz}, {gx, gy, gz}, radius} = session.prepared_site

        constants = [
          ux,
          uy,
          uz,
          gx,
          gy,
          gz,
          radius,
          :math.tan(SphericalScene.radians(session.solar_angle) / 2),
          session.solar_flux,
          session.area,
          session.reflectivity,
          session.transmission,
          session.min_elevation,
          session.solar_angle / 2,
          session.min_irradiance
        ]

        site = for value <- constants, into: <<>>, do: <<value::float-64>>

        result =
          Orbital.Reflector.Models.Illumination.Batch.run(
            IO.iodata_to_binary(packed),
            site
          )

        if match?({:error, _}, result),
          do: raise(ArgumentError, "invalid native illumination geometry")

        decoded =
          for <<range::float-64, elevation::float-64, target_sun::float-64, off_nadir::float-64,
                dx::float-64, dy::float-64, dz::float-64, nx::float-64, ny::float-64,
                nz::float-64, specular::float-64, shadow::float-64, incidence::float-64,
                ground_cosine::float-64, diameter::float-64, power::float-64,
                irradiance::float-64, elevation_margin::float-64, limb::float-64,
                irradiance_margin::float-64 <- result>> do
            scene = %{
              slant_range_km: range,
              elevation_deg: elevation,
              target_sun_elevation_deg: target_sun,
              off_nadir_deg: off_nadir,
              target_direction: {dx, dy, dz},
              spacecraft_sunlit?: shadow >= 0
            }

            {scene, if(specular >= 0, do: {nx, ny, nz}),
             {incidence, ground_cosine, diameter, power, irradiance},
             %{
               "shadow" => shadow,
               "specular" => specular,
               "elevation" => elevation_margin,
               "limb" => limb,
               "irradiance" => irradiance_margin
             }}
          end

        transformed =
          Enum.zip_with(decoded, environments, fn {scene, normal, metrics, margins}, env ->
            {%{scene | target_direction: SphericalScene.inertial(env, scene.target_direction)},
             normal && SphericalScene.inertial(env, normal), metrics, margins}
          end)

        {:ok, Map.new(Enum.zip(states, transformed))}

      error ->
        error
    end
  end
end
