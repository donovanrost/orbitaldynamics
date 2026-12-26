defmodule Orbital.Astro.Environment.AnalyticSun do
  @moduledoc """
  Low-precision geometric geocentric Sun, in km on EME2000 axes.
  Uses the mean anomaly, equation of centre and range from Montenbruck & Gill,
  Satellite Orbits §3.3.2, with the 6191.2 arcsecond/century secular longitude
  from Montenbruck & Pfleger's MiniSun (Astronomy on the Personal Computer).
  The resulting longitude is referred to the ecliptic of date. Annual IAU 2006
  ecliptic bases rotate it to EME2000. Epochs are TDB seconds past J2000.
  """
  @behaviour Orbital.Astro.Environment.Provider
  alias Orbital.Astro.Environment.EphemerisTime
  alias Orbital.Foundation.Vector3
  alias Orbital.Astro.EarthOrientation.{Matrix, Model}
  @lo -1_577_880_000
  @hi 3_155_716_800
  @year_s 31_557_600
  @provider_id "environment.provider.solar.analytic_sun"
  # Two basis vectors span the ecliptic. The final extra node brackets the
  # upper endpoint even when it falls beyond an integer Julian year.
  @bases (for i <- 0..151 do
            t = (@lo + i * @year_s) / 3_155_760_000
            eps = elem(Model.pfw06(t), 3)
            m = Matrix.multiply(Model.bias(), Matrix.transpose(Model.pmat06(t)))
            {Matrix.rotate(m, {1, 0, 0}), Matrix.rotate(m, {0, :math.cos(eps), :math.sin(eps)})}
          end)
         |> List.to_tuple()
  @identity "montenbruck_gill_sun_eme2000.v1"
  defstruct target: 10, observer: 399, axes: :eci_j2000, identity: @identity, lo: @lo, hi: @hi

  @impl true
  def id, do: "analytic_sun"

  @impl true
  def capabilities do
    %{
      "id" => @provider_id,
      "schema_contract" => "environment_provider_capability.v1",
      "category" => "solar_direction",
      "model" => @identity,
      "source" =>
        "Montenbruck and Gill, Satellite Orbits §3.3.2, with the secular longitude of Montenbruck and Pfleger, Astronomy on the Personal Computer (MiniSun)",
      "validation_level" => "analysis",
      "interpolation" => "analytic",
      "coverage" => %{
        "time_scale" => "tdb",
        "coverage_policy" => "analytic",
        "starts_at_s" => @lo,
        "ends_at_s" => @hi
      },
      "supported_bodies" => ["earth"],
      "supported_frames" => ["eci_j2000"],
      "supported_time_scales" => ["tdb", "tai", "utc"],
      "outputs" => ["position", "sun_direction"],
      "network_access" => false,
      "known_limits" => [
        "Geometric low-precision Sun without light time or aberration.",
        "Across 1801 monthly DE440 samples from 1950-01-01 to 2100-01-01 TDB, maximum errors were 0.01055 degrees and 13929 km. Calls outside this interval return a coverage error.",
        "At 30 days the GEO test orbit differed by 8.45 m with DE440 Moon held fixed."
      ]
    }
  end

  @doc false
  def geometry(epoch, :earth, :eci_j2000) do
    with t when is_number(t) <-
           EphemerisTime.tdb(Orbital.Foundation.Epoch.to_seconds(epoch), epoch.scale),
         {_, _, _} = pos <- position(%__MODULE__{}, t) do
      direction_product(pos)
    end
  end

  def geometry(_, _, _), do: {:error, :ephemeris_frame_or_origin_mismatch}

  @impl true
  def fetch(kind, opts) when kind in [:sun_direction, :position] do
    with true <- opts[:body] in [nil, :earth] and opts[:frame] in [nil, :eci_j2000],
         t when is_number(t) <- EphemerisTime.query_time(opts),
         {_, _, _} = pos <- position(%__MODULE__{}, t) do
      if kind == :position do
        {:ok, product("position", pos)}
      else
        {:ok, _, product} = direction_product(pos)
        {:ok, product}
      end
    else
      false -> {:error, :ephemeris_frame_or_origin_mismatch}
      error -> error
    end
  end

  def fetch(kind, _), do: {:error, {:unsupported_environment_product, kind}}

  defp direction_product(pos) do
    sun = Vector3.scale(pos, 1 / Vector3.norm(pos))
    {:ok, sun, product("sun_direction", sun)}
  end

  defp product(kind, vec),
    do: %{"provider_id" => @provider_id, "frame" => "eci_j2000", kind => Tuple.to_list(vec)}

  def position(%__MODULE__{}, t) when is_number(t) and t >= @lo and t <= @hi do
    evaluate(t)
  end

  def position(%__MODULE__{}, t), do: {:error, {:outside_ephemeris_coverage, 10, 399, t}}

  @doc "Prepare a geometric Sun position or state on EME2000 axes for a pair of Epochs."
  def prepare(window, opts \\ []) do
    provenance =
      Map.take(capabilities(), ~w(model source coverage known_limits))
      |> Map.merge(%{
        "kind" => "analytic",
        "fit_max_m" => 0.062,
        "fit_velocity_max_mm_s" => 0.018
      })

    # Align records with the annual basis changes.
    Orbital.Astro.Environment.Ephemeris.Analytic.prepare(
      10,
      provenance,
      window,
      opts,
      {div(@year_s, 16), 10},
      &evaluate/1
    )
  end

  defp evaluate(t) do
    centuries = t / 3_155_760_000
    m = 2 * :math.pi() * (0.9931267 + 99.9973583 * centuries)

    longitude =
      2 * :math.pi() *
        (0.7859444 + m / (2 * :math.pi()) +
           (6892 * :math.sin(m) + 72 * :math.sin(2 * m) + 6191.2 * centuries) / 1_296_000)

    range = 149_619_000 - 2_499_000 * :math.cos(m) - 21_000 * :math.cos(2 * m)
    x = range * :math.cos(longitude)
    y = range * :math.sin(longitude)
    year = (t - @lo) / @year_s
    i = trunc(year)
    fraction = year - i
    {a, b} = elem(@bases, i)
    {c, d} = elem(@bases, i + 1)

    {component(a, b, c, d, 0, x, y, fraction), component(a, b, c, d, 1, x, y, fraction),
     component(a, b, c, d, 2, x, y, fraction)}
  end

  defp component(a, b, c, d, i, x, y, f) do
    u = elem(a, i)
    v = elem(b, i)
    x * (u + f * (elem(c, i) - u)) + y * (v + f * (elem(d, i) - v))
  end
end
