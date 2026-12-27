defmodule Orbital.Events.CrosslinkTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.Crosslink, as: C
  alias Orbital.Foundation.{Ellipsoid, Vector3, Epoch, Frame, StateVector}
  alias Orbital.Events.{EventSearch, EventSearch.Source, EventDetectors.Crosslink}
  @q {1, 0, 0, 0}
  @sky C.environment(0, 1, [{{0, 0, 1}, {1.5e8, 0, 0}, {0, 3.8e5, 0}}])
  @g [kind: :az_el, attitude: {:inertial, @q}, mount: @q, keyhole: 0.01]
  @c 299_792.458
  defp track(r, v \\ {0, 0, 0}), do: C.track(C.pack([{0}, r, v]))
  defp sample(a, b, opts \\ []), do: C.sample(C.new!(opts), a, b, @sky)

  test "signed tangent proxy, segment endpoints and tilted ellipsoid" do
    for h <- [-0.0001, 0, 0.0001, 80] do
      s = sample(track({6378.137 + h, -900, 0}), track({6378.137 + h, 900, 0}))
      assert_in_delta s.clearance_km, h, 1.0e-9
      assert s.blocked == if(h < 0, do: 1, else: 0)
    end

    assert_in_delta sample(track({0, -1000, 6400}), track({0, 1000, 6400})).clearance_km,
                    43.247685755,
                    1.0e-8

    assert_in_delta sample(track({7100, 0, 0}), track({7000, 0, 0})).clearance_km, 621.863, 1.0e-9
    assert_raise ArgumentError, fn -> sample(track({0, 0, 0}), track({7100, 0, 0})) end
    :rand.seed(:exsss, {10, 2, 3})

    for pole <- [{0, 0, 1}, {1, 0, 0}], i <- 1..18 do
      sky = C.environment(0, 1, [{pole, {1.5e8, 0, 0}, {0, 3.8e5, 0}}])
      spin = fn {x, y, z} -> if pole == {1, 0, 0}, do: {z, y, -x}, else: {x, y, z} end
      lat = if i == 1, do: 89.999, else: :rand.uniform() * 180 - 90
      p = Ellipsoid.to_cartesian(Ellipsoid.wgs84(), lat, 20, 950)
      d = {:rand.uniform() * 800 - 400, 900, :rand.uniform() * 400 - 200}
      a = Vector3.subtract(p, Vector3.scale(d, :rand.uniform()))
      b = Vector3.add(a, d)

      expected =
        Enum.reduce(0..5000, 1.0e9, fn j, acc ->
          r = Vector3.add(a, Vector3.scale(d, j / 5000))
          min(acc, elem(Ellipsoid.from_cartesian(Ellipsoid.wgs84(), r), 2))
        end)

      s = C.sample(C.new!([]), track(spin.(a)), track(spin.(b)), sky)
      assert_in_delta s.clearance_km, expected, 1.0e-6
    end
  end

  test "two moving ends, classical Doppler and beacon-to-transmit point ahead" do
    s = sample(track({7000, 0, 0}, {1, 0, 0}), track({8000, 0, 0}, {3, 0, 0}))
    assert s.range_rate_km_s == 2
    assert s.light_ab_s == 1000 / (@c - 3)
    assert s.light_ba_s == 1000 / (@c + 1)
    assert s.doppler_ab == (@c - 3) / (@c - 1)
    assert s.doppler_ba == (@c + 1) / (@c + 3)
    assert s.paa_rad == 0

    s =
      sample(track({7180, 0, 0}, {0, 7.45, 0}), track({42164, 0, 0}, {0, -3.075, 0}),
        left: @g,
        right: @g
      )

    assert_in_delta s.paa_rad * 1.0e6, 70, 0.3
    assert s.paa_rad == -s.a_paa_y_rad
    assert s.b_paa_y_rad == s.paa_rad
    assert s.doppler_ab == 1
    assert s.light_ab_s == s.range_km / @c
  end

  test "circular co-orbital tracking on inertial and rotating axes" do
    for r <- [7000, 42164] do
      v = :math.sqrt(398_600.4418 / r)
      t = 0.2
      a = track({r, 0, 0}, {0, v, 0})
      b = track({r * :math.cos(t), r * :math.sin(t), 0}, {-v * :math.sin(t), v * :math.cos(t), 0})
      s = sample(a, b, left: @g, right: Keyword.put(@g, :attitude, :lvlh))
      assert_in_delta s.paa_rad, 4 * v * :math.sin(t / 2) / @c, 1.0e-16
      assert_in_delta s.a_az_rad_s, v / r, 1.0e-14

      for value <- [s.b_az_rad_s, s.b_el_rad_s, s.b_az_rad_s2, s.b_el_rad_s2, s.a_az_rad_s2],
          do: assert_in_delta(value, 0, 1.0e-14)
    end
  end

  test "cross-plane accelerations, sampled pose and singular keyhole" do
    a = track({7000, 0, 0})
    b = track({7100, 0, 0}, {1, 2, 3})
    s = sample(a, b, left: @g, mu: 0)
    assert_in_delta s.a_el_rad_s, 0.03, 1.0e-12
    assert_in_delta s.a_el_rad_s2, -0.0006, 1.0e-12
    assert_in_delta s.a_az_rad_s2, -0.0004, 1.0e-12
    a = put_elem(a, 2, C.pack([@q, {0, 0, 0.02}, {0, 0, 0.1}]))
    s = sample(a, b, left: Keyword.put(@g, :attitude, :sampled), mu: 0)
    assert_in_delta s.a_az_rad_s, 0, 1.0e-12
    assert_in_delta s.a_az_rad_s2, -0.1004, 1.0e-12
    s = sample(a, track({7000, 0, 100}), left: @g ++ [rates: {1, 1}])
    assert is_nil(s.a_az_rad) and is_nil(s.a_az_rad_s)
    assert s.binding == [:a_keyhole]
    assert s.margin < 0
  end

  test "sunlit limb includes a lit tangent, excludes a dark arc and angles use parallax" do
    a = track({7000, 0, 0})
    b = track({7000, 1000, 0})
    s = sample(a, b, left: @g)
    assert_in_delta s.a_limb_rad, :math.acos(6378.137 / 7000), 1.0e-12
    assert_in_delta s.a_moon_rad, :math.atan2(7000, 380_000), 1.0e-12
    s = sample(track({-7000, 0, 0}), track({-7000, 1000, 0}), left: @g ++ [limb: 0.5])
    assert is_nil(s.a_limb_rad)
    assert s.margins.a_limb > 0
  end

  test "Sun crossing agrees with analytic and scalar search; overlapping chunks retain acquisition" do
    model = C.new!(left: @g ++ [sun: :math.atan(0.2)])
    a = fn t -> {t, 7000, 0, 0, 0, 0, 0} end
    b = fn t -> {t, 7100, 10 * (t - 5), 0, 0, 10, 0} end
    rows = fn f -> C.track(C.pack(Enum.map(0..10, f))) end
    opts = [columns: :all, acquisition_s: 1, merge_gap_s: 5, time_tolerance_s: 1.0e-8]
    result = C.scan(model, rows.(a), rows.(b), @sky, opts)
    assert result == C.scan(model, rows.(a), rows.(b), @sky, [chunk_steps: 2] ++ opts)
    assert C.at(result, 5).a_sun_rad == 0
    [first, last] = result.windows
    assert first.usable_start_s == 1
    assert first.end_binding == [:a_sun]
    assert last.status == :retained
    assert_in_delta first.end_s, 3, 1.0e-7
    assert_in_delta last.usable_start_s, 7, 1.0e-7
    frame = Frame.earth_inertial_j2000()
    epoch = fn t -> Epoch.new!(t, :tai) end

    source = fn f ->
      Source.new!(
        fn t ->
          {_, x, y, z, u, v, w} = f.(t)
          {:ok, StateVector.new!({x, y, z}, {u, v, w}, epoch.(t), frame)}
        end,
        epoch.(0),
        epoch.(10),
        frame,
        %{"evaluation" => "analytic"}
      )
    end

    fun = Crosslink.usable("link", source.(b), model, @sky, value_tolerance: 1.0e-12)

    assert {:ok, r} =
             EventSearch.run(source.(a), [fun],
               starts_at: epoch.(0),
               ends_at: epoch.(10),
               max_check_step_s: 0.5,
               time_tolerance_s: 1.0e-7,
               max_iterations: 64,
               max_evaluations: 5000
             )

    [x, y] = hd(r["results"])["events"]
    assert_in_delta x["epoch_s"], first.end_s, 1.0e-7
    assert_in_delta y["epoch_s"], last.start_s, 1.0e-7
    assert x["metadata"]["binding"] == ["a_sun"]

    assert [%{status: :too_short}, %{status: :too_short}] =
             C.scan(model, rows.(a), rows.(b), @sky, acquisition_s: 4, merge_gap_s: 6).windows
  end

  test "sunlit disk against a visible-surface sweep near quadrature and crescents" do
    radius = 6378.137
    horizon = :math.asin(radius / 7000)
    model = C.new!(left: @g ++ [limb: 0.5])

    for phase <- [1.0, 1.57, 1.9], az <- [1.5, 2.1, 2.8] do
      sun = {1.5e8 * :math.cos(phase), 1.5e8 * :math.sin(phase), 0}
      sky = C.environment(0, 1, [{{0, 0, 1}, sun, {0, 380_000, 0}}])
      u = {-:math.cos(1.22), :math.sin(1.22) * :math.cos(az), :math.sin(1.22) * :math.sin(az)}
      r = {7000, 0, 0}
      s = C.sample(model, track(r), track(Vector3.add(r, Vector3.scale(u, 500))), sky)
      # Independent ray/sphere intersection over the visible disk.
      best =
        Enum.reduce(0..256, -1.0, fn i, best ->
          angle = horizon * i / 256
          dx = -:math.cos(angle)
          h = :math.sin(angle)
          dist = -7000 * dx - :math.sqrt(max(0, radius * radius - (7000 * h) ** 2))

          Enum.reduce(0..512, best, fn j, acc ->
            psi = :math.pi() * j / 512
            ray = {dx, h * :math.cos(psi), h * :math.sin(psi)}
            hit = Vector3.add(r, Vector3.scale(ray, dist))

            if Vector3.dot(hit, sun) >= radius * radius,
              do: max(acc, Vector3.dot(ray, u)),
              else: acc
          end)
        end)

      assert_in_delta s.a_sunlit_earth_rad, :math.acos(best), 0.009
      assert s.a_sunlit_earth_rad <= s.a_limb_rad + 1.0e-12
    end
  end

  test "continuous illumination at first light, and the inside of a lit disk" do
    s = sample(track({7000, 0, 0}), track({-7000, 0, 0}), left: @g ++ [limb: 0.1])
    assert s.a_sunlit_earth_rad == 0.0
    assert s.margins.a_limb < 0
    phase = :math.acos(6378.137 / 7000) + :math.acos(6378.137 / 1.5e8)

    for p <- [phase - 1.0e-8, phase + 1.0e-8] do
      sky =
        C.environment(0, 1, [
          {{0, 0, 1}, {1.5e8 * :math.cos(p), 1.5e8 * :math.sin(p), 0}, {0, 380_000, 0}}
        ])

      s =
        C.sample(C.new!(left: @g ++ [limb: 0.6]), track({7000, 0, 0}), track({7000, 100, 0}), sky)

      assert_in_delta s.margins.a_limb, 0, 1.0e-7
    end
  end

  test "column selection, parallel chunk seams, ties and explicit acceleration" do
    a = C.track(C.pack(for t <- 0..10, do: {t, 7000, 0, 0, 0, 0, 0}))
    b = C.track(C.pack(for t <- 0..10, do: {t, 7100, 10 * (t - 5), 0, 0, 10, 0}))

    m =
      C.new!(
        left: @g ++ [sun: 0.2],
        right: Keyword.put(@g, :mount, {0, 0, 0, 1}) ++ [field: {0, 0.3, -1, 1}]
      )

    result =
      C.scan(m, a, b, @sky, columns: [:range_km, :a_sun_rad], concurrency: 2, chunk_steps: 3)

    assert result.windows == C.scan(m, a, b, @sky).windows
    assert C.at(result, 5) == %{range_km: 100.0, a_sun_rad: 0.0}

    assert [
             %{start_binding: [:b_field], end_binding: [:a_sun]},
             %{start_binding: [:a_sun], end_binding: [:b_field]}
           ] = result.windows

    m = C.new!(left: @g ++ [paa: 0.00001], right: @g ++ [paa: 0.00001])

    s =
      C.sample(
        m,
        track({7000, 0, 0}),
        put_elem(track({7100, 0, 0}), 1, C.pack([{0, 1, 0}])),
        @sky
      )

    assert s.binding == [:a_paa, :b_paa]
    assert_in_delta s.a_az_rad_s2, 0.01, 1.0e-12
    assert_raise ArgumentError, fn -> C.new!(left: Keyword.delete(@g, :keyhole)) end
    assert_raise ArgumentError, fn -> C.scan(m, a, track({7100, 0, 0}), @sky) end
  end

  test "coarse environment from orientation timeline and geometric providers" do
    alias Orbital.Astro.{
      EarthOrientation.Timeline,
      FrameTransform,
      Environment.AnalyticSun,
      Environment.AnalyticMoon
    }

    {:ok, tl} = Timeline.prepare(:nominal, Epoch.new!(0, :tdb), Epoch.new!(1800, :tdb))

    row = fn t ->
      {:ok, r} =
        FrameTransform.prepare(
          Frame.earth_inertial_j2000(),
          Frame.itrf(),
          Epoch.new!(t, :tdb),
          tl
        )

      {elem(r.matrix, 2), AnalyticSun.position(%AnalyticSun{}, t), AnalyticMoon.position(t)}
    end

    model = C.new!(left: @g)
    a = C.track(C.pack([{900, 7000, 0, 0, 0, 0, 0}]))
    b = C.track(C.pack([{900, 7100, 50, 30, 0, 0, 0}]))
    coarse = C.sample(model, a, b, C.environment(0, 600, Enum.map(0..1800//600, row)))
    direct = C.sample(model, a, b, C.environment(0, 1, [row.(900)]))
    assert_in_delta coarse.a_sun_rad, direct.a_sun_rad, 1.0e-10
    assert_in_delta coarse.a_moon_rad, direct.a_moon_rad, 1.0e-10
    assert_in_delta coarse.clearance_km, direct.clearance_km, 1.0e-7
  end

  test "edge bindings follow bracket sign changes even with a smaller positive acceleration residual" do
    a = C.track(C.pack([{0, 7000, 0, 0, 0, 0, 0}, {1, 7000, 0, 0, 0, 0, 0}]))
    b = C.track(C.pack([{0, 7100, 0, 0, 1, 0, 0}, {1, 7101, 0, 0, 1, 0, 0}]))
    opts = [minimum: 100.25, left: @g ++ [accelerations: {1.0e-9, 1}]]
    model = C.new!(opts)
    [w] = C.scan(model, a, b, @sky, time_tolerance_s: 1.0).windows
    assert w.start_binding == [:minimum]
    assert w.end_binding == [:span]
    s = sample(track({7000, 0, 0}), track({7100.5, 0, 0}), opts)
    assert s.binding == [:a_az_acceleration]
    assert_in_delta s.margin, 1.0e-6, 1.0e-15
    s = sample(track({7000, 0, 0}), track({7100.5, 0, 0}), [scales: [minimum: 1.0e6]] ++ opts)
    assert s.binding == [:minimum]
    assert s.margin == 2.5e-7
    assert_raise ArgumentError, fn -> C.new!(scales: [minimum: 0]) end
    # The near endpoint is on the radial ray at a height of 721.863 km.
    m = C.new!(height: 722.113, minimum: 100.75)

    [w] =
      C.scan(
        m,
        b,
        C.track(C.pack([{0, 7200.5, 0, 0, 2, 0, 0}, {1, 7202.5, 0, 0, 2, 0, 0}])),
        @sky
      ).windows

    assert w.start_binding == [:line_of_sight, :minimum]
  end

  test "block screen preserves disjoint windows and dense bracket columns on irregular grids" do
    :rand.seed(:exsss, {3, 14, 15})

    fleet =
      for i <- 0..6, into: %{} do
        phase = :rand.uniform() * 6

        rows =
          for j <- 0..360 do
            t = j * 2 + j * j / 1000
            a = phase + t * (i + 1) * 0.005
            {t, 7000 * :math.cos(a), 7000 * :math.sin(a), 0, 0, 0, 0}
          end

        {i, C.track(C.pack(rows))}
      end

    for model <- [
          C.new!(height: 80, maximum: 3200),
          C.new!(
            height: 80,
            left: [kind: :fixed, attitude: {:inertial, @q}, mount: @q, cone: 2.5, sun: 0.5]
          )
        ] do
      sparse =
        Map.new(
          C.fleet(model, fleet, @sky, columns: [:a_sun_rad, :range_km], block: 6, concurrency: 2)
        )

      deferred =
        Map.new(
          C.fleet(model, fleet, @sky, columns: [:a_sun_rad, :range_km], block: 6, defer: true)
        )

      assert Map.keys(deferred) |> Enum.sort() == Enum.sort(Map.keys(sparse))

      for {pair, scan} <- sparse do
        spans = for <<s::float-native, e::float-native <- deferred[pair].intervals>>, do: {s, e}
        assert spans === Enum.map(scan.windows, &{&1.start_s, &1.end_s})
        assert deferred[pair].gather.(spans).columns === scan.columns
      end

      selected = [{0, 2}, {0, 3}, {1, 4}]
      subset = Map.take(fleet, [0, 1, 2, 3, 4]) |> Map.put(:unused, :invalid_track)

      assert Map.new(
               C.fleet(model, subset, @sky,
                 columns: [:a_sun_rad, :range_km],
                 block: 6,
                 pairs: [{2, 0}, {3, 0}, {0, 2}, {1, 4}]
               )
             ) == Map.take(sparse, selected)

      assert Enum.to_list(C.fleet(model, subset, @sky, pairs: [], concurrency: 2)) == []
      assert_raise ArgumentError, fn -> C.fleet(model, subset, @sky, pairs: [{0, 99}]) end
      assert Enum.any?(sparse, fn {_, s} -> length(s.windows) > 1 and s.count < 200 end)

      for {a, x} <- fleet, {b, y} <- fleet, a < b do
        dense =
          C.scan(model, x, y, @sky,
            columns: [:time_s, :light_ab_s, :light_ba_s, :a_sun_rad, :range_km]
          )

        case sparse[{a, b}] do
          nil ->
            assert dense.windows == []

          s ->
            assert s.windows == dense.windows

            by_time =
              Map.new(0..360, fn i ->
                row = C.at(dense, i)
                {row.time_s, row}
              end)

            for i <- 0..(s.count - 1) do
              row = C.at(s, i)
              assert row == by_time[row.time_s]
            end
        end
      end
    end
  end

  test "a requested Sun angle needs neither a mount nor a valid Moon direction" do
    a = C.track(C.pack([{0, 7000, 0, 0, 0, 0, 0}, {1, 7000, 0, 0, 0, 0, 0}]))
    b = C.track(C.pack([{0, 7000, 1, 0, 0, 0, 0}, {1, 7000, 1, 0, 0, 0, 0}]))
    sky = C.environment(0, 1, [{{0, 0, 1}, {1.5e8, 0, 0}, {7000, 0, 0}}])

    assert C.at(C.scan(C.new!([]), a, b, sky, columns: [:a_sun_rad]), 0).a_sun_rad ==
             :math.pi() / 2
  end
end
