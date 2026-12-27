defmodule Orbital.Link.GroundTest do
  use ExUnit.Case, async: true
  alias Orbital.Link.Optical
  alias Orbital.Link.Optical.Cloud
  @rad :math.pi() / 180
  @mode %{
    channel_bps: 1.0e9,
    net_fraction: 1,
    quantum_efficiency: 1,
    ber: 1.0e-9,
    implementation_db: 0,
    coding_db: 0,
    detector: :homodyne_bpsk
  }
  defp model(opts, extra \\ []) do
    tx = %{
      power_w: extra[:power] || 1,
      beam: {:gaussian, extra[:angle] || 1.0e-5},
      efficiencies: %{}
    }

    rx = %{
      diameter_m: extra[:diameter] || 0.1,
      obscuration: 0,
      efficiencies: %{},
      signal_efficiencies: %{},
      fov_rad: 0.001,
      filter_nm: 1,
      bodies: %{}
    }

    link = %{
      channel: Keyword.put_new(opts, :direction, :downlink),
      wavelength_m: extra[:wave] || 1.55e-6,
      bias_rad: extra[:bias] || 0,
      sigma_rad: extra[:sigma] || 0,
      compensation: {:tracking, 0.01, 0}
    }

    Optical.prepare(tx, rx, link, [@mode], %{margin_db: 0, jitter: extra[:jitter] || :mean})
  end

  defp row(m, el, paa \\ 0),
    do:
      Optical.budget(m, %{
        time_s: 0,
        range_km: 2000,
        paa_rad: paa,
        elevation_rad: el * @rad,
        background_w: 1.0e-12
      })

  test "HV 5/7 zenith and ITU-R P.1622-1 Table 2 point log variances" do
    r = row(model([], wave: 0.5e-6), 90)
    assert_in_delta r.fried_m, 0.0496, 0.0001
    assert_in_delta r.isoplanatic_rad, 7.02e-6, 0.03e-6

    for {wave, a, b} <- [
          {0.532, 0.23, 0.36},
          {0.85, 0.13, 0.21},
          {1.064, 0.10, 0.16},
          {1.55, 0.07, 0.10}
        ],
        {wind, x} <- [{21, a}, {30, b}] do
      r =
        row(
          model([profile: {:hv, wind, 1.7e-14, :ground}, telescope_m: 5.5], wave: wave * 1.0e-6),
          75
        )

      assert_in_delta r.rytov_variance, x, 0.007
      assert r.log_variance < r.rytov_variance
      assert_in_delta r.scintillation_index, :math.exp(r.log_variance) - 1, 1.0e-14
    end
  end

  test "untracked short beam and effective wander recover the long exposure mean even at the floor" do
    for angle <- [1.0e-6, 3.0e-5] do
      m = model([direction: :untracked, launch_diameter_m: 0.15], angle: angle)

      for el <- [10, 35, 90] do
        r = row(m, el)
        assert r.wander_limited == (angle == 1.0e-6)
        assert_in_delta r.spreading * r.terms.pointing, :math.pow(angle / r.long_rad, 2), 1.0e-13

        assert_in_delta r.long_rad * r.long_rad,
                        r.short_rad * r.short_rad +
                          2 * r.effective_wander_rad * r.effective_wander_rad,
                        1.0e-21
      end
    end
  end

  test "anisoplanatism uses full point-ahead even with perfect tracking" do
    m = model(direction: {:precompensated, :ideal}, launch_diameter_m: 0.1)
    r = row(m, 60)
    assert_in_delta row(m, 60, r.isoplanatic_rad).anisoplanatic, :math.exp(-1), 1.0e-14
    assert row(m, 60, 0.01).fade_probability == 1
  end

  test "phase, altitude, caller profile, background, explicit domain" do
    m =
      model(
        phase: {:residual, 0.134},
        altitude_m: 2000,
        extinction: {:visibility_km, 23},
        background_max_w: 2.0e-12
      )

    r = row(m, 55)
    assert r.phase < 1 and r.background_w == 1.0e-12
    assert r.phase > row(m, 15).phase
    assert_raise ArgumentError, fn -> row(m, 4) end
    m = model(profile: [{0, 0}, {500, 0}], extinction: {:depths, 0, {0.1, 8000}, {0.2, 1000}})
    r = row(m, 90)
    assert r.fried_m == :infinity
    assert_in_delta r.extinction, :math.exp(-0.3), 1.0e-8
    assert r.log_variance == 0
  end

  test "schedule integrates at exact edges without changing scheduled service" do
    m = model([])

    cols =
      Map.new(
        [time_s: [0, 10], range_km: [1000, 1000], paa_rad: [0, 0], elevation_rad: [1, 1]],
        fn {key, xs} -> {key, for(x <- xs, into: <<>>, do: <<x::float-native>>)} end
      )

    scan = %{
      count: 2,
      columns: cols,
      windows: [%{start_s: 0, end_s: 10, usable_start_s: 1, status: :acquired}]
    }

    [w] = Optical.evaluate(m, scan, schedule: [{0, 3, 1}, {5, 10, 0.2}]).windows
    assert w.closed_s == 9
    assert_in_delta w.expected_s, 3, 1.0e-10
    assert_in_delta w.expected_bits, 3.0e9, 1
  end

  test "UTC bins and heterogeneous diversity" do
    table = Cloud.table([List.duplicate(0.3, 24) | List.duplicate(List.duplicate(0.7, 24), 11)])

    assert Cloud.schedule(table, ~U[2024-01-31 23:59:55Z], 0, 4000) == [
             {0.0, 5.0, 0.3},
             {5.0, 4000.0, 0.7}
           ]

    assert_in_delta Cloud.diversity([{0, [0.2, 0.5]}]), 0.6, 1.0e-15
    assert Cloud.diversity([{1, [0.2, 0.5]}]) == 0.5
    :rand.seed(:exsss, {12, 34, 56})

    hit =
      Enum.count(1..50000, fn _ ->
        u = :rand.uniform()
        v = if :rand.uniform() < 0.6, do: u, else: :rand.uniform()
        u < 0.2 or v < 0.5 or :rand.uniform() < 0.3
      end)

    assert_in_delta Cloud.diversity([{0.6, [0.2, 0.5]}, {1, [0.3]}]), hit / 50000, 0.008
  end

  test "combined Rice and lognormal fades against independent Cartesian normal integration" do
    for {bias, sigma} <- [{0.0, 2.0e-6}, {2.0e-6, 1.0e-6}, {7.0e-6, 1.0e-8}, {1.0e-6, 3.0e-6}] do
      opts = [bias: bias, sigma: sigma, jitter: {:fade, 0.01}]
      base = row(model([], opts), 45)

      for ratio <- [0.25, 0.7, 1.1, base.received_w / base.on_axis_w] do
        power = base.required_w / (ratio * base.on_axis_w)
        r = row(model([], [power: power] ++ opts), 45)
        variance = r.log_variance
        # Average the conditional lognormal CDF over independent x,y errors.
        sum =
          for i <- -180..180, j <- -180..180, reduce: 0.0 do
            acc ->
              x = i / 24
              y = j / 24
              d2 = :math.pow(bias + x * sigma, 2) + :math.pow(y * sigma, 2)
              z = (:math.log(ratio) + 2 * d2 / 1.0e-10 + variance / 2) / :math.sqrt(2 * variance)
              acc + 0.5 * :math.erfc(-z) * :math.exp(-(x * x + y * y) / 2)
          end

        assert_in_delta r.fade_probability, sum / (2 * :math.pi() * 24 * 24), 1.0e-5
        if ratio == base.received_w / base.on_axis_w, do: assert(r.fade_probability <= 0.01)
      end
    end
  end

  test "lognormal allocation at a single random factor and weak-theory sample counts" do
    m =
      model([direction: {:precompensated, :ideal}, launch_diameter_m: 0.1],
        jitter: {:fade, 0.001}
      )

    r = row(m, 10)
    assert r.weak_limit

    assert_in_delta :math.log(r.scintillation_allocation),
                    -3.090232306167813 * :math.sqrt(r.log_variance) - r.log_variance / 2,
                    1.0e-12

    cols =
      Map.new(
        [
          time_s: [0, 5, 10],
          range_km: [1000, 1000, 1000],
          paa_rad: [0, 0, 0],
          elevation_rad: [10 * @rad, 10 * @rad, 1]
        ],
        fn {key, xs} -> {key, for(x <- xs, into: <<>>, do: <<x::float-native>>)} end
      )

    scan = %{
      count: 3,
      columns: cols,
      windows: [%{start_s: 0, end_s: 10, usable_start_s: 0, status: :acquired}]
    }

    [w] = Optical.evaluate(m, scan).windows
    assert w.weak_limit_samples == 2
  end
end
