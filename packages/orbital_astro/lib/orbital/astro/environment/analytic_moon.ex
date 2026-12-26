defmodule Orbital.Astro.Environment.AnalyticMoon do
  @moduledoc """
  Geometric Earth-to-Moon position in EME2000 km, 1950–2100 TDB.
  Uses Meeus chapter 47 without light time. TDB seconds from J2000 are
  the dynamical time argument. Use prepare/2 for repeated queries or velocity.
  """
  @behaviour Orbital.Astro.Environment.Provider
  alias Orbital.Astro.EarthOrientation.{Matrix, Model}
  alias Orbital.Astro.Environment.{Ephemeris, EphemerisTime}
  @lo -1_577_880_000
  @hi 3_155_716_800
  @model "meeus_moon_eme2000.v1"
  @provider "environment.provider.ephemeris.analytic_moon"
  @source "Meeus, Astronomical Algorithms (1998), ch. 47 via ERFA moon98"
  @coverage %{"starts_at_s" => @lo, "ends_at_s" => @hi, "time_scale" => "tdb"}
  @provenance %{
    "kind" => "analytic",
    "model" => @model,
    "source" => @source,
    "coverage" => @coverage,
    "time_argument" => "TDB as dynamical time",
    "de440" => %{
      "sample_step_s" => 43200,
      "direction_max_arcsec" => 18.34,
      "direction_rms_arcsec" => 2.900,
      "range_max_km" => 12.89,
      "range_rms_km" => 2.967,
      "position_max_km" => 31.78,
      "position_rms_km" => 6.099
    }
  }
  @impl true
  def id, do: "analytic_moon"
  @impl true
  def capabilities do
    %{
      "id" => @provider,
      "schema_contract" => "environment_provider_capability.v1",
      "category" => "ephemeris",
      "model" => @model,
      "source" => @source,
      "validation_level" => "analysis",
      "interpolation" => "analytic",
      "coverage" => @coverage,
      "supported_bodies" => ["earth"],
      "supported_frames" => ["eci_j2000"],
      "supported_time_scales" => ~w(tdb tt tai utc),
      "outputs" => ["position"],
      "network_access" => false,
      "provenance" => @provenance,
      "known_limits" => ["Geometric only. DE440 errors are sampled maxima, not guarantees."]
    }
  end

  @impl true
  def fetch(:position, opts) do
    with true <- opts[:body] in [nil, :earth] and opts[:frame] in [nil, :eci_j2000],
         {:ok, t, model} <- EphemerisTime.query_time(opts, Keyword.get(opts, :time_options, [])),
         {_, _, _} = p <- position(t) do
      {:ok,
       %{
         "provider_id" => @provider,
         "position" => Tuple.to_list(p),
         "target" => 301,
         "observer" => 399,
         "frame" => "eci_j2000",
         "provenance" =>
           if(model, do: Map.put(@provenance, "tdb_model", model), else: @provenance)
       }}
    else
      false -> {:error, :ephemeris_frame_or_origin_mismatch}
      error -> error
    end
  end

  def fetch(kind, _), do: {:error, {:unsupported_environment_product, kind}}

  @doc "Fit a bounded position or state handle for Ephemeris queries over two Epochs."
  def prepare(window, opts \\ []) do
    Ephemeris.Analytic.prepare(
      301,
      Map.merge(@provenance, %{"fit_max_m" => 0.00233, "fit_velocity_max_mm_s" => 0.0494}),
      window,
      opts,
      {172_800, 8},
      &evaluate/1
    )
  end

  def position(t) when is_number(t) and t >= @lo and t <= @hi, do: evaluate(t)
  def position(t), do: {:error, {:outside_ephemeris_coverage, 301, 399, t}}

  # Adapted from ERFA moon98.c (2023-03-20), derived from SOFA.
  # Copyright (C) 2013-2023, NumFOCUS Foundation. See priv/lunar/ERFA_LICENSE.
  # Multipliers of D, M, M', F followed by degrees and (for range) metres.
  @longitude_range [
    {2, 0, -1, -2, 0.000000, 8752.0},
    {2, 0, 3, 0, 0.000294, 0.0},
    {1, 1, -1, 0, 0.000299, 0.0},
    {0, 2, 1, 0, -0.000323, 1165.0},
    {2, -1, 2, 0, 0.000327, 0.0},
    {4, 0, -3, 0, 0.000330, 0.0},
    {3, 0, -2, 0, -0.000340, 0.0},
    {1, 1, 1, 0, 0.000351, 0.0},
    {0, 0, 2, -2, -0.000381, -4421.0},
    {2, 1, 0, -2, -0.000399, 0.0},
    {1, 0, -2, 0, -0.000487, -1739.0},
    {4, -1, 0, 0, 0.000520, -1571.0},
    {0, 0, 4, 0, 0.000537, -1117.0},
    {4, 0, 1, 0, 0.000549, -1423.0},
    {2, -1, 0, -2, 0.000596, 0.0},
    {2, 1, -2, 0, 0.000691, 0.0},
    {2, 2, -1, 0, -0.000700, 2354.0},
    {0, 2, -1, 0, -0.000713, -2117.0},
    {4, -1, -2, 0, 0.000759, -1897.0},
    {2, 1, 1, 0, -0.000810, 2616.0},
    {3, 0, -1, 0, -0.000892, 3258.0},
    {0, 0, 2, 2, -0.001110, 0.0},
    {4, -1, -1, 0, 0.001215, -3958.0},
    {2, 0, 0, 2, -0.001595, 0.0},
    {2, 0, 1, -2, -0.001773, 4130.0},
    {2, -2, -1, 0, 0.002048, -4950.0},
    {0, 2, 0, 0, -0.002069, 0.0},
    {0, 1, 2, 0, -0.002120, 5751.0},
    {2, -2, 0, 0, 0.002236, -9884.0},
    {1, 0, 1, 0, -0.002348, 6322.0},
    {2, -1, -2, 0, 0.002390, 10056.0},
    {2, 0, -1, 2, -0.002602, 0.0},
    {0, 1, -2, 0, -0.002689, -7003.0},
    {2, 0, -3, 0, 0.003665, 14403.0},
    {4, 0, 0, 0, 0.003861, -11650.0},
    {2, 0, 2, 0, 0.003994, -10445.0},
    {2, -1, 1, 0, 0.004036, -12831.0},
    {1, 1, 0, 0, 0.004987, -16675.0},
    {1, 0, -1, 0, -0.005163, -8379.0},
    {2, 1, 0, 0, -0.006766, 30824.0},
    {2, 1, -1, 0, -0.007888, 24208.0},
    {4, 0, -2, 0, 0.008548, -21636.0},
    {0, 0, 3, 0, 0.010034, -23210.0},
    {4, 0, -1, 0, 0.010675, -34782.0},
    {0, 0, 1, -2, 0.010980, 79661.0},
    {0, 0, 1, 2, -0.012528, 0.0},
    {2, 0, 0, -2, 0.015327, 10321.0},
    {0, 1, 1, 0, -0.030383, 104_755.0},
    {1, 0, 0, 0, -0.034720, 108_743.0},
    {0, 1, -1, 0, -0.040923, -129_620.0},
    {2, -1, 0, 0, 0.045758, -204_586.0},
    {2, 0, 1, 0, 0.053322, -170_733.0},
    {2, -1, -1, 0, 0.057066, -152_138.0},
    {2, 0, -2, 0, 0.058793, 246_158.0},
    {0, 0, 0, 2, -0.114332, -3149.0},
    {0, 1, 0, 0, -0.185116, 48888.0},
    {0, 0, 2, 0, 0.213618, -569_925.0},
    {2, 0, 0, 0, 0.658314, -2_955_968.0},
    {2, 0, -1, 0, 1.274027, -3_699_111.0},
    {0, 0, 1, 0, 6.288774, -20_905_355.0}
  ]
  @latitude [
    {2, -2, 0, 1, 0.000107},
    {4, -1, 0, -1, 0.000115},
    {1, 0, -1, -1, -0.000119},
    {4, 0, 1, -1, 0.000132},
    {1, 0, 1, -1, -0.000164},
    {4, -1, -1, -1, 0.000166},
    {4, 0, -2, -1, 0.000176},
    {0, 1, 2, 1, -0.000177},
    {2, -1, -2, -1, 0.000181},
    {1, 0, 1, 1, -0.000185},
    {2, 1, -1, -1, -0.000220},
    {0, 1, -2, -1, -0.000220},
    {1, 1, 0, 1, 0.000223},
    {1, 1, 0, -1, 0.000223},
    {2, 1, 1, -1, -0.000229},
    {0, 0, 1, 3, -0.000283},
    {2, -2, 0, -1, 0.000302},
    {2, -1, 1, 1, 0.000315},
    {4, 0, 0, 1, 0.000331},
    {2, 1, 0, 1, -0.000351},
    {2, 1, -1, 1, -0.000366},
    {2, 0, -3, -1, 0.000421},
    {2, 0, 2, 1, 0.000422},
    {0, 0, 3, -1, 0.000439},
    {2, 0, -2, 1, -0.000451},
    {2, -1, 1, -1, 0.000491},
    {2, 0, 2, -1, 0.000596},
    {2, 0, 0, -3, 0.000607},
    {4, 0, -2, 1, 0.000671},
    {0, 0, 1, -3, 0.000777},
    {4, 0, -1, 1, 0.000833},
    {4, 0, 0, -1, 0.001021},
    {0, 0, 3, 1, 0.001107},
    {1, 0, 0, -1, -0.001335},
    {0, 1, 0, -1, -0.001344},
    {0, 1, 1, -1, -0.001410},
    {0, 1, 1, 1, -0.001475},
    {1, 0, 0, 1, -0.001491},
    {0, 1, -1, 1, -0.001565},
    {0, 0, 0, 3, -0.001749},
    {0, 1, 0, 1, -0.001794},
    {4, 0, -1, -1, 0.001828},
    {0, 1, -1, -1, -0.001870},
    {2, -1, -1, -1, 0.002065},
    {2, -1, 0, 1, 0.002211},
    {2, -1, -1, 1, 0.002463},
    {2, 1, 0, -1, -0.003359},
    {2, 0, 1, 1, 0.004200},
    {2, 0, -2, -1, 0.004324},
    {2, -1, 0, -1, 0.008216},
    {0, 0, 2, -1, 0.008822},
    {2, 0, 1, -1, 0.009266},
    {0, 0, 2, 1, 0.017198},
    {2, 0, 0, 1, 0.032573},
    {2, 0, -1, -1, 0.046271},
    {2, 0, -1, 1, 0.055413},
    {2, 0, 0, -1, 0.173237},
    {0, 0, 1, -1, 0.277693},
    {0, 0, 1, 1, 0.280602},
    {0, 0, 0, 1, 5.128122}
  ]
  @rad :math.pi() / 180
  @bias Model.bias()
  defp evaluate(seconds) do
    t = seconds / 3_155_760_000

    l =
      angle(
        218.31665436 +
          t * (481_267.88123421 + t * (-0.0015786 + t * (1 / 538_841 - t / 65_194_000)))
      )

    d =
      angle(
        297.8501921 +
          t * (445_267.1114034 + t * (-0.0018819 + t * (1 / 545_868 + t / 113_065_000)))
      )

    m = angle(357.5291092 + t * (35999.0502909 + t * (-0.0001536 + t / 24_490_000)))

    mp =
      angle(
        134.9633964 + t * (477_198.8675055 + t * (0.0087414 + t * (1 / 69699 - t / 14_712_000)))
      )

    f =
      angle(
        93.272095 +
          t * (483_202.0175233 + t * (-0.0036539 + t * (1 / 3_526_000 + t / 863_310_000)))
      )

    a1 = @rad * (119.75 + 131.849 * t)
    a2 = @rad * (53.09 + 479_264.290 * t)
    a3 = @rad * (313.45 + 481_266.484 * t)
    e = 1 - t * (0.002516 + 0.0000074 * t)
    weights = {1.0, e, e * e}
    dl = 0.003958 * :math.sin(a1) + 0.001962 * :math.sin(l - f) + 0.000318 * :math.sin(a2)

    db =
      -0.002235 * :math.sin(l) + 0.000382 * :math.sin(a3) +
        0.000175 * (:math.sin(a1 - f) + :math.sin(a1 + f)) + 0.000127 * :math.sin(l - mp) -
        0.000115 * :math.sin(l + mp)

    {delta, range} =
      Enum.reduce(@longitude_range, {dl, 385_000_560.0}, fn {i, j, k, h, x, y}, {lon, r} ->
        arg = i * d + j * m + k * mp + h * f
        w = elem(weights, abs(j))
        {lon + x * w * :math.sin(arg), r + y * w * :math.cos(arg)}
      end)

    lat =
      Enum.reduce(@latitude, db, fn {i, j, k, h, x}, b ->
        b + x * elem(weights, abs(j)) * :math.sin(i * d + j * m + k * mp + h * f)
      end) * @rad

    lon = l + @rad * delta
    r = range / 1000
    xy = r * :math.cos(lat)
    p = {xy * :math.cos(lon), xy * :math.sin(lon), r * :math.sin(lat)}
    {gamma, phi, psi, _} = Model.pfw06(t)

    gcrs =
      Matrix.rotate(
        Matrix.rz(-gamma),
        Matrix.rotate(Matrix.rx(-phi), Matrix.rotate(Matrix.rz(psi), p))
      )

    Matrix.rotate(@bias, gcrs)
  end

  defp angle(degrees), do: @rad * :math.fmod(degrees, 360.0)
end
