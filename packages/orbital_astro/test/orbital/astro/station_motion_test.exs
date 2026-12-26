defmodule Orbital.Astro.StationMotionTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{StationMotion, Topocentric}
  alias Orbital.Astro.StationMotion.{BLQ, Ocean, Solid, Site}
  alias Orbital.Astro.Tides.Arguments
  alias Orbital.Astro.EarthOrientation.{Matrix, Model, Timeline, Series}
  alias Orbital.Astro.Environment.Ephemeris
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Vector3, as: V

  @dir "test/fixtures/station_motion/"
  @blq File.read!(@dir <> "hardisp.blq")
  @reference "../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_station_motion/reference.csv"

  defp rows(file),
    do:
      for(
        line <- File.stream!(@dir <> file),
        do: Enum.map(String.split(line), &String.to_float/1)
      )

  defp vectors(values), do: values |> Enum.chunk_every(3) |> Enum.map(&List.to_tuple/1)
  defp error(a, b), do: V.norm(V.subtract(a, b))

  test "Chapter 6 phase, Doodson definitions and rotation rates" do
    t = 299_164_245
    a = Arguments.at(:conventional, t, t)
    assert a.delaunay == Model.fundamental(Model.centuries(t))

    assert_in_delta Arguments.angle({1, 1, 0, 0, 0, 0}, a.doodson),
                    Arguments.delaunay_angle(a, {1, 0, 0, 0, 0, 0}),
                    1.0e-14

    diff = elem(a.doodson, 0) - elem(Arguments.at(:tdfrph, t, t).doodson, 0)
    assert_in_delta :math.sin(diff) * 648_000 / :math.pi(), -20.89935, 0.00001

    for convention <- [:step2, :tdfrph, :conventional] do
      k = {2, -1, 1, 0, 1, -1}
      phase = fn h -> Arguments.angle(k, Arguments.at(convention, t + h, t + h).doodson) end

      assert_in_delta Arguments.angle(k, Arguments.at(convention, t, t).rates),
                      (phase.(5) - phase.(-5)) / 10,
                      1.0e-12
    end
  end

  test "DEHANTTIDEINEL A–C with UT1 set to UTC" do
    # Case D repeats C's expected vector despite different inputs and a Sun at 0.06 AU.
    dates = [~D[2009-04-13], ~D[2012-07-13], ~D[2015-07-15]]

    for {date, row} <- Enum.zip(dates, rows("dehant.txt")) do
      [r, sun, moon, expected] = vectors(row)
      t = (Date.diff(date, ~D[2000-01-01]) - 0.5) * 86400
      tt = Epoch.new!(t, :utc) |> Epoch.convert!(:tt) |> Epoch.to_seconds()
      actual = Solid.displacement(Solid.basis(r), Solid.epoch(sun, moon, tt, t))
      assert error(actual, expected) < 1.0e-8
    end
  end

  if path = System.get_env("OCEAN_NIF") do
    @path path
    test "optional native kernel reproduces the portable sum and rate" do
      :ok = Orbital.Astro.StationMotion.Native.load(@path)
      {:ok, sites} = BLQ.parse(@blq)

      for {_, b} <- sites, i <- 0..23 do
        t = 299_164_245 + i * 3600
        args = Arguments.at(:tdfrph, t + 66.184, t)
        {r, v} = Ocean.state(Ocean.prepare(b), Ocean.epoch(args))
        {x, y} = Ocean.state(Ocean.prepare(b, :native), Ocean.epoch(args, :native))
        assert error(x, r) < 1.0e-15
        assert error(y, v) < 1.0e-18
      end
    end
  end

  test "HARDISP both stations over 24 hours, U/S/W, and analytic velocity" do
    {:ok, sites} = BLQ.parse(@blq)
    expected = rows("hardisp.txt")
    assert length(expected) == 48

    for {name, index} <- [{"ONSALA", 0}, {"REYKJAVIK", 24}] do
      coeff = Ocean.prepare(sites[name])
      assert length(coeff) == 342
      at = fn t -> Ocean.state(coeff, Ocean.epoch(Arguments.at(:tdfrph, t + 66.184, t))) end

      for i <- 0..23 do
        t = 299_164_245 + i * 3600
        {{u, w, s}, rate} = at.(t)

        for {a, b} <- Enum.zip([u, s, w], Enum.at(expected, index + i)),
            do: assert_in_delta(a, b, 1.0e-6)

        assert error(rate, V.scale(V.subtract(elem(at.(t + 1), 0), elem(at.(t - 1), 0)), 0.5)) <
                 1.0e-12
      end
    end
  end

  test "BLQ locates malformed fields and preserves CMC" do
    assert {:ok, %{"ONSALA" => %{cmc: :yes}}} = BLQ.parse("$$ CMC: YES (CM)\n" <> @blq)

    for {text, line, j, reason} <- [
          {"$$ CMC: maybe", 1, 1, :invalid_cmc},
          {"A\n", 3, 1, :truncated_block},
          {"A\n1 2", 2, 3, :field_count},
          {@blq <> "onsala", 21, 1, :duplicate_station},
          {String.replace(@blq, ".00123", "NaN"), 5, 2, :invalid_number},
          {String.replace(@blq, ".00352", "1e999"), 5, 1, :invalid_number},
          {String.replace(@blq, ".00352", "-.00352"), 5, 1, :negative_amplitude},
          {String.replace(@blq, "-64.7", "361"), 8, 1, :phase_range}
        ] do
      assert {:error, %{line: ^line, field: ^j, reason: ^reason}} = BLQ.parse(text)
    end
  end

  test "Orekit stock and original arguments, ocean loading and tectonics" do
    {:ok, sites} = BLQ.parse(@blq)
    lines = File.stream!(@reference) |> Enum.drop(1)
    assert length(lines) == 12

    for line <- lines do
      [name | fields] = String.split(String.trim(line), ",")
      [tt, ut, x, y, z | rest] = Enum.map(fields, &String.to_float/1)
      [stock, dehant, ocean, plate] = vectors(rest)
      r = {x, y, z}

      d =
        Solid.displacement(
          Solid.basis(r),
          Solid.epoch(
            {137_859_926_952.015, 54_228_127_881.435, 23_509_422_341.696},
            {-179_996_231.920342, -312_468_450.131567, -169_288_918.592160},
            tt,
            ut
          )
        )

      assert error(d, stock) < 0.00016
      assert error(d, dehant) < 1.0e-8

      site =
        Site.new!(name, V.scale(r, 0.001),
          velocity_m_year: {0.012, -0.021, 0.003},
          reference_epoch: Epoch.new!(0, :tt)
        )

      topo =
        Topocentric.prepare(
          site.position_km,
          site.surface.latitude_deg,
          site.surface.longitude_deg
        )

      {{u, w, s}, _} =
        Ocean.state(Ocean.prepare(sites[name]), Ocean.epoch(Arguments.at(:tdfrph, tt, ut)))

      assert error(Matrix.rotate(Matrix.transpose(topo.basis), {-w, -s, u}), ocean) < 2.0e-5

      [{:ok, p}] =
        StationMotion.evaluate(%{models: [:plate]}, [{site, Epoch.new!(tt, :tt)}], %{
          frame_policy: Timeline.nominal()
        })

      assert error(p.displacement_m, plate) < 1.0e-9
      assert p.velocity_m_s == V.scale(site.velocity_m_year, 1 / 31_557_600)
    end
  end

  test "sparse evaluation restores input order and reports incomplete model data" do
    site = Site.new!(:s, {6378, 0, 0})
    t = Epoch.new!(830_000_000, :tt)
    env = %{frame_policy: Timeline.nominal()}
    pairs = [{site, t}, {site, Epoch.add(t, 1)}, {site, t}]
    model = %{models: []}
    [a, b, c] = StationMotion.evaluate(model, pairs, env)
    assert a == c and a != b
    assert [a, b, c] == Enum.to_list(StationMotion.stream(model, pairs, env))

    for {name, reason} <- [
          plate: :plate_velocity_and_epoch_required,
          solid: :geocentric_sun_moon_states_required,
          ocean: :blq_required,
          pole: :measured_eop_required
        ] do
      assert [{:error, ^reason}] = StationMotion.evaluate(%{models: [name]}, [{site, t}], env)
    end
  end

  test "geocentric Sun and Moon agree with independent SPK and CIO reduction in both frames" do
    # dev/tide_bodies_reference.py uses the published Bulletin A sample at midnight.
    alias Orbital.Astro.{FrameTransform, Tides.Bodies}
    alias Orbital.Foundation.Frame

    {:ok, series} =
      Series.parse(File.read!("test/fixtures/earth_orientation/b_end.txt"), subdaily: [])

    t = Epoch.new!((61345 - 51544.5) * 86400, :utc)
    window = {Epoch.add(t, -20), Epoch.add(t, 20)}
    {:ok, tl} = Timeline.prepare(series, elem(window, 0), elem(window, 1))
    {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
    [sun_ref, moon_ref] = rows("bodies.txt") |> Enum.map(&vectors/1)

    for axes <- [:icrf, :eci_j2000], frame <- [Frame.gcrf(), Frame.earth_inertial_j2000()] do
      {:ok, sun} = Ephemeris.prepare(k, :sun, :earth, window, axes: axes)
      {:ok, moon} = Ephemeris.prepare(k, :moon, :earth, window, axes: axes)
      {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, t, tl)
      {:ok, {solar, lunar}} = Bodies.sample(%{sun: sun, moon: moon}, tr, frame)

      for {{r, v}, [position, velocity]} <- [{solar, sun_ref}, {lunar, moon_ref}] do
        direction = :math.atan2(V.norm(V.cross(r, position)), V.dot(r, position))
        assert direction < 1.0e-9
        assert error(r, position) < 1.0e-9 * V.norm(position)
        assert error(v, velocity) < 1.0e-6 * V.norm(velocity)
      end
    end
  end

  test "measured polar motion and SPK velocity against a fourth order stencil" do
    {:ok, series} = Series.parse(File.read!("test/fixtures/earth_orientation/b_end.txt"))
    t = Epoch.new!((61345 - 51544.5) * 86400 + 3600, :utc)
    window = {Epoch.add(t, -20), Epoch.add(t, 20)}
    {:ok, tl} = Timeline.prepare(series, elem(window, 0), elem(window, 1))
    {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
    {:ok, sun} = Ephemeris.prepare(k, :sun, :earth, window)
    {:ok, moon} = Ephemeris.prepare(k, :moon, :earth, window)
    site = Site.new!(:test, {3000, 4000, -4000})
    config = %{models: [:solid], sun: sun, moon: moon}
    pairs = for i <- -2..2, do: {site, Epoch.add(t, i * 5)}

    [a, b, c, d, e] =
      for {:ok, s} <- StationMotion.evaluate(config, pairs, %{frame_policy: tl}), do: s

    diff =
      V.add(
        V.subtract(a.displacement_m, e.displacement_m),
        V.scale(V.subtract(d.displacement_m, b.displacement_m), 8)
      )

    assert error(c.velocity_m_s, V.scale(diff, 1 / 60)) < 1.0e-7
    {:ok, as} = Orbital.Astro.Environment.AnalyticSun.prepare(window)
    {:ok, am} = Orbital.Astro.Environment.AnalyticMoon.prepare(window)

    [{:ok, analytic}] =
      StationMotion.evaluate(%{config | sun: as, moon: am}, [{site, t}], %{frame_policy: tl})

    assert error(c.displacement_m, analytic.displacement_m) < 0.0002
    assert error(c.velocity_m_s, analytic.velocity_m_s) < 1.0e-7

    pole = %{models: [:pole]}

    assert [{:error, :measured_eop_required}] =
             StationMotion.evaluate(pole, [{site, t}], %{frame_policy: Timeline.nominal()})

    [{:ok, out}] = StationMotion.evaluate(pole, [{site, t}], %{frame_policy: tl})
    {:ok, p, _} = Timeline.parameters(tl, t)
    y = Epoch.to_seconds(out.transform.tt) / 31_557_600
    m1 = p.xp_rad * 648_000 / :math.pi() - (55 + 1.677 * y) / 1000
    m2 = (320.5 + 3.460 * y) / 1000 - p.yp_rad * 648_000 / :math.pi()
    theta = :math.atan2(5000, -4000)
    q = 0.6 * m1 + 0.8 * m2
    up = -0.033 * :math.sin(2 * theta) * q
    north = 0.009 * :math.cos(2 * theta) * q
    east = 0.009 * :math.cos(theta) * (0.8 * m1 - 0.6 * m2)

    topo =
      Topocentric.prepare(
        site.position_km,
        90 - theta * 180 / :math.pi(),
        :math.atan2(4, 3) * 180 / :math.pi()
      )

    assert error(Matrix.rotate(topo.basis, out.displacement_m), {east, north, up}) < 1.0e-12
  end
end
