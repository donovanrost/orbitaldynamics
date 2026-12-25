defmodule Orbital.Evidence.ModelReport.AstronomySuites do
  @moduledoc "Offline comparisons against extracted ERFA routines and independently executed PyERFA vectors."
  alias Orbital.Astro.{FrameTransform, Topocentric}
  alias Orbital.Astro.EarthOrientation.{Matrix, Model, Parameters}
  alias Orbital.Evidence.{StandardSuite, ModelReport.SuiteSource}

  alias Orbital.Foundation.{
    CentralBody,
    Ellipsoid,
    Epoch,
    Frame,
    LeapSeconds,
    StateVector,
    TimeScale,
    Vector3
  }

  @cio "environment.earth_rotation.cio"
  @teme "environment.earth_rotation.teme"
  @equinox "environment.frames.equinox"
  @time "time.scales"
  @station "geometry.wgs84_station"
  @edges %{
    "taitt" => {:tai, :tt},
    "tttai" => {:tt, :tai},
    "taiutc" => {:tai, :utc},
    "utctai" => {:utc, :tai},
    "tttcg" => {:tt, :tcg},
    "tcgtt" => {:tcg, :tt},
    "tdbtcb" => {:tdb, :tcb},
    "tcbtdb" => {:tcb, :tdb},
    "utcut1" => {:utc, :ut1},
    "ut1utc" => {:ut1, :utc},
    "taiut1" => {:tai, :ut1},
    "ut1tai" => {:ut1, :tai}
  }
  @groups [
    {@cio, ~w(era00 sp00 xys06a bpn2xy s06 c2ixys pom00 c2tcio c2t06a)},
    {@teme, ~w(gmst82)},
    {@equinox, ~w(bp06 ee06a eo06a eors gmst06 gst06a nut06a pfw06 pmat06 pnm06a)},
    {@time, ~w(dat_1 dat_2 dat_3) ++ Map.keys(@edges)},
    {"geometry.geodetic_conversion", ~w(gd2gc gc2gd gd2gce gc2gde)},
    {@station, ~w(hd2ae)}
  ]
  @degrees 180 / :math.pi()
  def sources, do: routines() ++ frames()

  def routines do
    suite = StandardSuite.load!("erfa")
    all = JSON.decode!(suite.members["cases.json"])

    for {model, names} <- @groups do
      checks =
        Enum.flat_map(names, fn name ->
          row = Map.fetch!(all, name)
          observed = evaluate(name, row["inputs"]) |> flatten()
          expected = row["checks"]

          if length(observed) != length(expected),
            do: raise("incomplete ERFA comparison for #{name}")

          for {actual, check} <- Enum.zip(observed, expected) do
            {want, bound} =
              if Map.has_key?(@edges, name) do
                [day | _] = row["inputs"]
                {epoch_seconds(day, check["expected"]), 86400 * check["tolerance"]}
              else
                {check["expected"], check["tolerance"]}
              end

            SuiteSource.check(name <> "." <> check["label"], actual, want, bound)
          end
        end)

      source(
        suite,
        model,
        "ERFA 2.0.1 routine vectors: " <> Enum.join(Enum.sort(names), ", "),
        checks
      )
    end
  end

  defp flatten(t) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.flat_map(&flatten/1)
  defp flatten(n) when is_number(n), do: [n]
  defp matrix(rows), do: rows |> Enum.map(&List.to_tuple/1) |> List.to_tuple()
  defp sec(a, b), do: (a - 2_451_545 + b) * 86400
  defp epoch_seconds(a, b), do: (a - 2_451_545) * 86400 + b * 86400
  defp t(a, b), do: Model.centuries(sec(a, b))

  defp evaluate("gd2gc", ["WGS84" | args]),
    do: evaluate("gd2gce", [6_378_137, 1 / 298.257223563 | args])

  defp evaluate("gc2gd", ["WGS84" | args]),
    do: evaluate("gc2gde", [6_378_137, 1 / 298.257223563 | args])

  defp evaluate("gd2gce", [a, f, lon, lat, h]) do
    shape = Ellipsoid.new!(:reference, a / 1000, f)
    Ellipsoid.to_cartesian(shape, lat * @degrees, lon * @degrees, h / 1000) |> Vector3.scale(1000)
  end

  defp evaluate("gc2gde", [a, f, [x, y, z]]) do
    shape = Ellipsoid.new!(:reference, a / 1000, f)
    {lat, lon, h} = Ellipsoid.from_cartesian(shape, {x / 1000, y / 1000, z / 1000})
    {lon / @degrees, lat / @degrees, h * 1000}
  end

  defp evaluate("bpn2xy", [m]), do: Model.xy(matrix(m))
  defp evaluate("bp06", _), do: Model.bias()
  defp evaluate("pmat06", [a, b]), do: Model.pmat06(t(a, b))
  defp evaluate("pnm06a", [a, b]), do: Model.pnm06a(t(a, b))
  defp evaluate("pfw06", [a, b]), do: Model.pfw06(t(a, b))
  defp evaluate("nut06a", [a, b]), do: Model.nut06a(t(a, b))
  defp evaluate("era00", [a, b]), do: Model.era(sec(a, b))
  defp evaluate("gmst82", [a, b]), do: Model.gmst82(sec(a, b))
  defp evaluate("gmst06", [a, b, c, d]), do: Model.gmst06(sec(a, b), sec(c, d))
  defp evaluate("gst06a", [a, b, c, d]), do: Model.gst06(sec(a, b), sec(c, d))
  defp evaluate("eo06a", [a, b]), do: Model.eo06(sec(a, b))
  defp evaluate("ee06a", [a, b]), do: Model.ee06(sec(a, b))
  defp evaluate("eors", [m, s]), do: Model.eors(matrix(m), s)
  defp evaluate("sp00", [a, b]), do: Model.sp(t(a, b))
  defp evaluate("xys06a", [a, b]), do: Model.xys(sec(a, b))
  defp evaluate("s06", [a, b, x, y]), do: Model.s06(t(a, b), x, y)
  defp evaluate("c2ixys", [x, y, s]), do: Model.celestial(x, y, s)
  defp evaluate("pom00", [x, y, s]), do: Model.polar(x, y, s)

  defp evaluate("c2tcio", [celestial, era, polar]),
    do: compose(matrix(celestial), era, matrix(polar))

  defp evaluate("c2t06a", [a, b, c, d, xp, yp]) do
    {x, y, s} = Model.xys(sec(a, b))

    compose(
      Model.celestial(x, y, s),
      Model.era(sec(c, d)),
      Model.polar(xp, yp, Model.sp(t(a, b)))
    )
  end

  defp evaluate("hd2ae", [ha, dec, lat]) do
    site = Topocentric.prepare({0, 0, 0}, lat * @degrees, 0)
    ray = {:math.cos(dec) * :math.cos(ha), -:math.cos(dec) * :math.sin(ha), :math.sin(dec)}
    {:ok, look} = Topocentric.look_angles(site, ray, {0, 0, 0})
    {look.azimuth_deg / @degrees, look.elevation_deg / @degrees}
  end

  defp evaluate("dat_" <> _, [y, m, d]) do
    utc = Date.diff(Date.new!(y, m, d), ~D[2000-01-01]) * 86400 - 43200
    LeapSeconds.tai_minus_utc(utc)
  end

  defp evaluate(name, [a, b | delta]) when is_map_key(@edges, name) do
    {from, to} = Map.fetch!(@edges, name)
    seconds = epoch_seconds(a, b)

    dut1 =
      case {name, delta} do
        {n, [ut1_tai]} when n in ["ut1tai", "taiut1"] ->
          ut1_tai + LeapSeconds.tai_minus_utc(seconds)

        {_, [ut1_utc]} ->
          ut1_utc

        {_, []} ->
          0
      end

    Epoch.to_seconds(Epoch.convert!(Epoch.new!(seconds, from), to, ut1_utc: dut1))
  end

  defp compose(c, era, p), do: Matrix.multiply(p, Matrix.multiply(Matrix.rz(era), c))

  def frames do
    suite = StandardSuite.load!("frames")
    truth = JSON.decode!(suite.members["frames.json"])
    utc = Epoch.new!(800_000_000, :utc)

    {:ok, p} =
      Parameters.new(%{
        ut1_utc_s: 0.317,
        xp_arcsec: 0.15,
        yp_arcsec: -0.27,
        dx_mas: 0.22,
        dy_mas: -0.14,
        lod_s: 0.0013
      })

    {:ok, prepared} = FrameTransform.prepare(Frame.teme(), Frame.itrf(), utc, p)

    matrix_checks =
      for {row, i} <- Enum.with_index(truth["teme_to_itrf_matrix"]) do
        norm("teme.matrix.row#{i}", elem(prepared.matrix, i), row, 8.0e-14)
      end

    rows = [
      {@cio, Frame.gcrf(), [Frame.itrf()], []},
      {@teme, Frame.itrf(), [Frame.teme()], matrix_checks},
      {@equinox, Frame.gcrf(), [Frame.mod(), Frame.tod(), Frame.earth_inertial_j2000()], []}
    ]

    measured =
      for {model, from, destinations, extra} <- rows do
        [r, v] = Enum.map(truth[Atom.to_string(from.name)], &List.to_tuple/1)
        input = StateVector.new!(r, v, utc, from)

        checks =
          Enum.flat_map(destinations, fn dst ->
            {:ok, %{state: state}} =
              FrameTransform.transform(input, dst, CentralBody.earth(), {:iers, p, :exact})

            label = Atom.to_string(dst.name)
            [r, v] = truth[label]

            [
              norm(label <> ".position_km", state.position_km, r, 2.0e-8),
              norm(label <> ".velocity_km_s", state.velocity_km_s, v, 2.0e-11)
            ]
          end)

        {id, entry, links} =
          source(
            suite,
            model,
            "PyERFA Cartesian states at UTC J2000 + 800000000 s with fixed EOP.",
            extra ++ checks
          )

        if model == @cio do
          params =
            Map.merge(Orbital.Artifact.Encoding.stringify_keys(p.supplied), %{
              "utc_j2000_s" => Epoch.to_seconds(utc),
              "gcrf_position_km" => Tuple.to_list(r),
              "gcrf_velocity_km_s" => Tuple.to_list(v)
            })

          {id, Map.put(entry, "parameters", params), links}
        else
          {id, entry, links}
        end
      end

    %{"sites" => sites, "rows" => rows} = JSON.decode!(suite.members["tdb.json"])
    observers = Enum.map(sites, &List.to_tuple/1)

    # Retain the worst sample for each model and location in the report.
    tdb =
      rows
      |> Enum.map(fn [s, ut, geo, x, y, z, _, _] ->
        [
          offset_check(s, :circular_179, geo, "geocentre", 9.3e-6),
          offset_check(s, :fairhead_bretagnon, geo, "geocentre", 1.0e-12)
          | Enum.zip([observers, [x, y, z], 1..3])
            |> Enum.map(fn {site, expected, i} ->
              offset_check(s, {:fairhead_bretagnon, site, ut}, expected, "site_#{i}", 1.0e-12)
            end)
        ]
      end)
      |> Enum.zip_with(fn checks -> Enum.max_by(checks, & &1["error"]) end)

    [
      source(
        suite,
        @time,
        "Largest PyERFA dtdb residuals across #{length(rows)} dates over 1900–2100 at the geocentre and three sites.",
        tdb
      )
      | measured
    ]
  end

  defp offset_check(s, model, expected, site, bound) do
    field = "#{TimeScale.tdb_model_id(model)}.#{site}.epoch_#{s}"
    SuiteSource.check(field, TimeScale.tdb_minus_tt(s, model), expected, bound)
  end

  defp norm(label, actual, row, bound),
    do:
      SuiteSource.check(
        label,
        Vector3.norm(Vector3.subtract(actual, List.to_tuple(row))),
        0.0,
        bound
      )

  defp source(suite, model, regime, checks) do
    id = String.replace_prefix(suite.descriptor.kind, "standard_suite.", "") <> "." <> model

    SuiteSource.source(
      id,
      if(model == @cio, do: @cio <> ".reference_samples", else: model),
      regime,
      checks,
      suite,
      Map.new(checks, &{&1["field"], &1["tolerance"]}),
      if(model == @station, do: "analysis", else: "validated")
    )
  end
end
