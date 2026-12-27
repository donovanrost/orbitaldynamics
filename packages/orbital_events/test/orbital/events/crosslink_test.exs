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
end
