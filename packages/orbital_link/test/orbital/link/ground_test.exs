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
      beam: extra[:beam] || {:gaussian, extra[:angle] || 1.0e-5},
      efficiencies: %{}
    }

    rx = %{
      diameter_m: extra[:diameter] || 0.1,
      obscuration: extra[:obscuration] || 0,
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

  test "annular averaging preserves the finite-pupil weak limit for both fade shapes" do
    profile = [{0, 0}, {8999, 0}, {9000, 1.0e-21}, {9001, 0}]
    clear = row(model([profile: profile], diameter: 0.4), 90)

    for e <- [0.3, 0.999] do
      rx = [diameter: 0.4, obscuration: e]
      weak = row(model([profile: profile], rx), 90)
      assert weak.rytov_variance == clear.rytov_variance
      assert weak.aperture_log_variance == weak.log_variance
      assert weak.log_variance > clear.log_variance

      for shape <- [:lognormal, :gamma_gamma] do
        extended = row(model([profile: profile, scintillation: {:extended_rytov, shape}], rx), 90)
        assert extended.aperture_log_variance == weak.log_variance
        assert_in_delta extended.log_variance / weak.log_variance, 1, 1.0e-9
      end
    end
  end

  test "pointing and atmospheric fluctuations combine as independent intensities" do
    for beam <- [nil, {:aperture, 0.15, 0.2, 1.0}] do
      fixed = row(model([], beam: beam), 30)
      assert fixed.pointing_scintillation_index == 0
      assert fixed.received_scintillation_index == fixed.scintillation_index
      r = row(model([], beam: beam, sigma: 3.0e-6, bias: 4.0e-6), 30)
      assert r.pointing_scintillation_index > 0

      assert_in_delta 1 + r.received_scintillation_index,
                      (1 + r.scintillation_index) * (1 + r.pointing_scintillation_index),
                      1.0e-12

      if is_nil(beam) do
        moment = fn n -> :math.exp(-0.32 * n / (1 + 0.36 * n)) / (1 + 0.36 * n) end
        assert_in_delta r.pointing_scintillation_index, moment.(2) / moment.(1) ** 2 - 1, 1.0e-12
      end
    end

    dark = row(model([], beam: {:aperture, 0.15, 0.2, 1.0}, bias: 0.01, sigma: 1.0e-6), 30)
    assert is_nil(dark.pointing_scintillation_index)
    assert is_nil(dark.received_scintillation_index)
    up = row(model(direction: :untracked), 30)
    assert is_nil(up.pointing_scintillation_index)
    assert up.received_scintillation_index == up.scintillation_index
  end

  test "extended downlinks saturate and leave the weak law selectable" do
    assert row(model([]), 5) == row(model(scintillation: :weak), 5)
    assert row(model([]), 5).weak_limit
    assert_raise ArgumentError, fn -> model(scintillation: :unknown) end

    for shape <- [:lognormal, :gamma_gamma] do
      law = {:extended_rytov, shape}
      assert_raise ArgumentError, fn -> model(direction: :untracked, scintillation: law) end
      r = row(model([scintillation: law], diameter: 0.001), 5)
      assert r.rytov_variance > 1
      refute r.weak_limit
      assert_in_delta r.large_scale_log_strength, 0.20126998, 1.0e-7
      assert_in_delta r.small_scale_log_strength, 0.58257303, 1.0e-7

      assert_in_delta r.log_variance,
                      r.large_scale_log_strength + r.small_scale_log_strength,
                      1.0e-14

      assert_in_delta r.scintillation_index, :math.exp(r.log_variance) - 1, 1.0e-14

      vacuum = row(model(scintillation: law, profile: [{0, 0}, {100, 0}]), 10)
      assert vacuum.scintillation_index == 0 and vacuum.scintillation_allocation == 1
    end
  end

  test "vanishing turbulence approaches the point lognormal law and support padding is inert" do
    profile = [{0, 1.0e-20}, {10000, 1.0e-20}, {10001, 0}]
    opts = [diameter: 0.00016, jitter: {:fade, 0.001}]

    [ln, gg] =
      for shape <- [:lognormal, :gamma_gamma] do
        law = {:extended_rytov, shape}
        r = row(model([profile: profile, scintillation: law], opts), 90)
        assert r.rytov_variance < 0.003
        assert_in_delta r.log_variance / r.rytov_variance, 1, 0.001
        r
      end

    assert_in_delta gg.scintillation_allocation, ln.scintillation_allocation, 1.0e-5

    si = fn p ->
      row(model([profile: p, scintillation: {:extended_rytov, :lognormal}], diameter: 0.4), 25).scintillation_index
    end

    assert_in_delta si.(profile) / si.(profile ++ [{50000, 1.0e-35}]), 1, 1.0e-10
  end

  test "gamma-gamma outage and split allocation against continuous gamma and Rice quadrature" do
    # Integrate the regularized incomplete gamma over the second log-gamma
    # density and the Rice offset, using the pupil integral for the last case.
    for {sigma, bias, beam, ratio, probability} <- [
          {0, 0, nil, 0.6420686199758431, 0.4926838182},
          {2, 0, nil, 0.5471347866025214, 0.4932897061},
          {3, 4, nil, 0.5066169923655894, 0.6322843603},
          {3, 4, {:aperture, 0.15, 0.2, 1.0}, 0.5066169923655894, 0.6506102472}
        ] do
      m =
        model([scintillation: {:extended_rytov, :gamma_gamma}],
          diameter: 0.001,
          beam: beam,
          sigma: sigma * 1.0e-6,
          bias: bias * 1.0e-6,
          jitter: {:fade, 0.001}
        )

      r = row(m, 5)
      expected = if sigma == 0, do: 0.00279188, else: 0.00161181
      assert_in_delta r.scintillation_allocation, expected, 1.0e-6
      range = 2000 * :math.sqrt(ratio * r.on_axis_w / r.required_w)

      result =
        Optical.budget(m, %{
          time_s: 0,
          range_km: range,
          paa_rad: 0,
          elevation_rad: 5 * @rad,
          background_w: 1.0e-12
        })

      assert_in_delta result.fade_probability, probability, 1.0e-5
    end
  end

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

  test "Gaussian pupil OTF and trace tilt agree with independent quadrature" do
    # HV 5/7 at 1550 nm. Direct integration in pupil separation and
    # azimuth, without the log-separation convolution used by the kernel.
    angle = 1.55e-6 / (:math.pi() * 0.12)

    for {dir, gain, h, tilt} <- [
          {:untracked, [], 0.16549480, 0.88930672},
          {{:precompensated, :adaptive}, [gain: :unity], 0.64478416, 0.25152306},
          {{:precompensated, :adaptive}, [], 0.65348115, 0.24979405},
          {{:precompensated, :tilt}, [], 0.46269456, 0.24899535}
        ] do
      r = row(model([direction: dir] ++ gain, angle: angle), 43.5, 50.0e-6)
      assert_in_delta (angle / r.long_rad) ** 2, h, 0.0002
      assert_in_delta r.residual_tilt_rad / angle, tilt, 0.0001

      assert_in_delta r.terms.pointing * r.spreading * r.anisoplanatic,
                      (angle / r.long_rad) ** 2,
                      1.0e-12

      assert r.core_fraction >= 0 and r.core_fraction <= 1
      assert r.halo_rad >= angle
      assert r.core_fraction / (1 + 4 * (r.residual_tilt_rad / angle) ** 2) <= h + 0.0002
    end
  end

  test "full beacon correction approaches Fried at small separation and has a finite domain" do
    m = model(direction: {:precompensated, :adaptive})
    r = row(m, 60)
    assert r.regime == :vacuum and r.correction_gain == 1 and r.residual_tilt_rad == 0
    assert r.anisoplanatic == 1
    t = 1.0e-8
    small = row(m, 60, t)

    assert_in_delta (r.long_rad / small.long_rad) ** 2,
                    :math.exp(-:math.pow(t / r.isoplanatic_rad, 5 / 3)),
                    1.0e-6

    far = row(m, 60, 50.0e-6)
    assert far.residual_rad == 0 and far.correlation < 1
    assert far.long_rad > r.long_rad and far.long_rad < 2 * r.long_rad
    refute row(m, 60, 0.0005).domain_limit
    outside = row(m, 60, 0.00051)
    assert outside.domain_limit and outside.received_w == 0 and outside.fade_probability == 1
    assert row(model([direction: :untracked], angle: 1.0e-6), 60).near_field
  end

  test "tilt correction projects out the fitted slope and follows the quadratic small-separation law" do
    opts = [profile: [{8999, 0}, {9000, 1.0e-12}, {9001, 0}]]
    free = row(model([direction: :untracked] ++ opts), 90)
    m = model([direction: {:precompensated, :tilt}, gain: :unity] ++ opts)
    t = row(m, 90)
    assert_in_delta (1.0e-5 / t.short_rad) ** 2, 0.95712347, 1.0e-6
    assert t.residual_tilt_rad == 0 and t.long_rad == t.short_rad

    assert_in_delta row(m, 90, 2.0e-8).residual_tilt_rad / row(m, 90, 1.0e-8).residual_tilt_rad,
                    2,
                    0.001

    for mode <- [:tilt, :adaptive] do
      dir = {:precompensated, mode}
      auto = row(model([direction: dir] ++ opts), 90, 0.0005)
      unity = row(model([direction: dir, gain: :unity] ++ opts), 90, 0.0005)
      assert auto.correction_gain < 0.3
      assert_in_delta auto.long_rad / free.long_rad, 1, 0.04

      assert_in_delta (unity.residual_tilt_rad / free.residual_tilt_rad) ** 2,
                      2 * (1 - row(m, 90, 0.0005).correlation),
                      0.001

      assert unity.long_rad > free.long_rad
    end
  end

  test "uplink options are explicit and a zero profile leaves the vacuum beam" do
    for opts <- [
          [direction: :downlink, gain: :unity],
          [direction: :untracked, gain: :unity],
          [direction: :untracked, phase: :none],
          [direction: {:precompensated, :tilt}, gain: :bad]
        ] do
      assert_raise ArgumentError, fn -> model(opts) end
    end

    for dir <- [:untracked, {:precompensated, :tilt}, {:precompensated, :adaptive}] do
      r = row(model(direction: dir, profile: [{0, 0}, {100, 0}]), 42, 50.0e-6)
      assert r.regime == :vacuum and r.long_rad == 1.0e-5 and r.residual_tilt_rad == 0
    end
  end

  test "joint uplink allocation and moments include mechanical jitter and fixed bias" do
    # Independent adaptive quadrature over the Rice pointing density
    # and lognormal modulation of a two-dof noncentral chi-square CDF.
    for {bias, sigma, expected, si} <- [
          {0, 0, 0.12235709, 0.11598125},
          {0, 2.0e-6, 0.25808134, 0.16323953},
          {3.0e-6, 1.0e-6, 0.31177549, 0.17558149}
        ] do
      m =
        model([direction: {:precompensated, :adaptive}],
          bias: bias,
          sigma: sigma,
          jitter: {:fade, 0.01}
        )

      a = row(m, 30, 50.0e-6)

      at = fn power ->
        Optical.budget(m, %{
          time_s: 0,
          range_km: 2000 * :math.sqrt(power / a.required_w),
          paa_rad: 50.0e-6,
          elevation_rad: 30 * @rad
        })
      end

      assert_in_delta at.(0.55 * a.on_axis_w).fade_probability, expected, 1.0e-5
      assert_in_delta at.(a.received_w).fade_probability, 0.01, 1.0e-5
      assert_in_delta a.scintillation_index, si, 1.0e-7
      assert_in_delta :math.exp(a.log_variance) - 1, si, 1.0e-7
      assert_in_delta a.aperture_log_variance, 0.08710871, 1.0e-7
      assert_in_delta a.allocated_loss_db, a.mean_loss_db, 1.0e-12
      assert_in_delta Enum.product(Map.values(a.terms)) / a.received_w, 1, 1.0e-12
    end
  end

  test "perfect phase correction preserves aperture-averaged fluctuations" do
    opts = [direction: {:precompensated, :adaptive}, gain: :unity]

    samples =
      for w <- [0.025, 0.12, 0.245] do
        m = model(opts, angle: 1.55e-6 / (:math.pi() * w), jitter: {:fade, 0.01})
        a = row(m, 30)
        assert a.core_fraction == 1 and a.residual_tilt_rad == 0
        assert a.log_variance == a.aperture_log_variance
        assert a.log_variance > 0 and a.log_variance < a.rytov_variance

        assert_in_delta :math.log(a.scintillation_allocation),
                        -2.32634787404084 * :math.sqrt(a.log_variance) - a.log_variance / 2,
                        1.0e-12

        a.log_variance
      end

    assert [small, medium, large] = samples
    assert small > medium and medium > large
  end

  test "outage resolves a steep core-to-halo crossover with and without bias" do
    # Direct adaptive quadrature of the Rice density times the
    # conditional lognormal-Rician CDF at a fixed threshold / peak ratio.
    angle = 1.55e-6 / (:math.pi() * 0.245)

    for {dir, bias, ratio, probability} <- [
          {:untracked, 0, 0.6, 0.6710585531},
          {{:precompensated, :adaptive}, 0.4 * angle, 0.1, 0.1971377341}
        ] do
      m = model([direction: dir], angle: angle, bias: bias)
      r = row(m, 10, 50.0e-6)

      sample = %{
        time_s: 0,
        range_km: 2000 * :math.sqrt(ratio * r.on_axis_w / r.required_w),
        paa_rad: 50.0e-6,
        elevation_rad: 10 * @rad
      }

      assert_in_delta Optical.budget(m, sample).fade_probability, probability, 1.0e-6
    end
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

    for el <- [-90, -1, 0, 4] do
      invalid = row(m, el)
      assert invalid.domain_limit and is_nil(invalid.fried_m)
      assert invalid.received_w == 0 and invalid.fade_probability == 1
      assert invalid.mode_index == 0 and invalid.information_rate_bps == 0
    end

    assert_raise ArgumentError, fn -> row(m, 91) end
    assert_raise ArgumentError, fn -> row(m, -91) end
    a = model(absorption: 0.2)
    b = model(absorption: {0.2, 2000})
    assert_in_delta row(a, 90).extinction, row(b, 90).extinction, 1.0e-12
    assert row(b, 10).extinction < row(a, 10).extinction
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
      model([direction: {:precompensated, :adaptive}],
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
          paa_rad: [0, 50.0e-6, 50.0e-6],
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

    for shape <- [:lognormal, :gamma_gamma] do
      down = model(scintillation: {:extended_rytov, shape})
      assert [%{weak_limit_samples: 0}] = Optical.evaluate(down, scan).windows
    end

    assert w.vacuum_samples == 1
    assert w.core_samples + w.mixed_samples + w.halo_samples == 1
    assert w.near_field_samples == 0
  end

  test "slant interpolation agrees with direct midpoint quadrature away from table nodes" do
    m = model([])
    k = 2 * :math.pi() / 1.55e-6

    # One-metre height quadrature with direct integration of the disk
    # transform against the Fresnel spectrum at each slant distance.
    for {e, filtered} <- [{7.23, 1.73083657}, {24.7, 0.16139529}, {71.2, 0.02660403}] do
      r = row(m, e)
      u = :math.sin(e * @rad)

      {j, a, b} =
        for i <- 0..19999, reduce: {0.0, 0.0, 0.0} do
          {j, a, b} ->
            z = i + 0.5
            x = 6_371_000 * u
            root = :math.sqrt(x * x + z * (12_742_000 + z))
            s = root - x

            cn =
              8.148e-56 * 441 * :math.pow(z, 10) * :math.exp(-z / 1000) +
                2.7e-16 * :math.exp(-z / 1500) + 1.7e-14 * :math.exp(-z / 100)

            w = cn * (6_371_000 + z) / root
            {j + w, a + w * :math.pow(s, 5 / 6), b + w * :math.pow(s, 5 / 3)}
        end

      ref = 2.25 * :math.pow(k, 7 / 6) * a
      assert_in_delta r.rytov_variance / ref, 1, 1.0e-4
      assert_in_delta r.fried_m * :math.pow(0.423 * k * k * j, 0.6), 1, 1.0e-4
      assert_in_delta r.isoplanatic_rad * :math.pow(2.91 * k * k * b, 0.6), 1, 1.0e-4

      assert_in_delta r.log_variance / filtered, 1, 0.0005
    end
  end

  test "Barrios et al. Table 1 GEO range and receive gain, with the modified profile of eq. 2" do
    for {h, d, e, km, fried, path} <- [
          {2300, 0.246, 46.7, 37506.69, 0.5714, -289.66},
          {667, 0.1002, 41.5, 37879.70, 0.2387, -289.75}
        ] do
      profile =
        for z <- 0..20000//50 do
          x = h + z

          {z,
           1.7e-14 * :math.exp(-h / 700 - z / 100) +
             5.94e-53 * :math.pow(21 / 27, 2) * :math.pow(x, 10) * :math.exp(-x / 1000) +
             2.7e-16 * :math.exp(-x / 1500)}
        end

      angle = :math.sqrt(8) * 1.55e-6 / (:math.pi() * d)

      m =
        model([profile: profile, altitude_m: h, direction: :untracked],
          diameter: 0.25,
          angle: angle
        )

      r = Optical.budget(m, %{range_km: km, time_s: 0, paa_rad: 0, elevation_rad: e * @rad}, :ba)
      assert_in_delta r.terms_db.path, path, 0.01
      assert_in_delta r.terms_db.rx_gain, 114.10, 0.01
      assert_in_delta r.fried_m / fried, 1, 0.04
      assert_in_delta Enum.product(Map.values(r.terms)) / r.received_w, 1, 1.0e-12
    end
  end

  test "separate allocations stay below independently inverted product quantiles" do
    sigma = 1.5e-6
    # Cartesian midpoint quadrature over platform errors. Combine cells
    # with equal squared radius before inverting the Gaussian mixture.
    for bias_sigma <- [0, 1, 4] do
      masses =
        for i <- -80..80, j <- -80..80, reduce: %{} do
          weights ->
            radius = (i + 10 * bias_sigma) ** 2 + j * j
            weight = :math.exp(-(i * i + j * j) / 200) / (200 * :math.pi())
            Map.update(weights, radius, weight, &(&1 + weight))
        end

      shifts = for {r, w} <- masses, do: {2 * r / 100 * :math.pow(sigma / 1.0e-5, 2), w}

      for p <- [0.001, 0.01, 0.1] do
        m = model([], bias: bias_sigma * sigma, sigma: sigma, jitter: {:fade, p})

        for el <- [20, 45, 85] do
          r = row(m, el)
          v = r.log_variance
          s = :math.sqrt(2 * v)

          {lo, hi} =
            Enum.reduce(1..24, {-40.0, 0.0}, fn _, {lo, hi} ->
              mid = (lo + hi) / 2

              prob =
                Enum.reduce(shifts, 0.0, fn {shift, w}, sum ->
                  sum + w * 0.5 * :math.erfc(-(mid + shift + v / 2) / s)
                end)

              if prob < p, do: {mid, hi}, else: {lo, mid}
            end)

          assert hi - lo < 3.0e-6
          assert :math.log(r.received_w / r.on_axis_w) <= lo
        end
      end
    end
  end
end
