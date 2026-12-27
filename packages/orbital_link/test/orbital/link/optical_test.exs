defmodule Orbital.Link.OpticalTest do
  use ExUnit.Case, async: true
  alias Orbital.Link.{Capacity, Optical}
  @tx %{power_w: 1, beam: {:gaussian, 1.0e-5}, efficiencies: %{}}
  @rx %{
    diameter_m: 0.1,
    obscuration: 0,
    efficiencies: %{},
    signal_efficiencies: %{},
    fov_rad: 0.001,
    filter_nm: 1,
    bodies: %{}
  }
  @link %{wavelength_m: 1.55e-6, bias_rad: 0, sigma_rad: 0, compensation: :none}
  @mode %{
    channel_bps: 1.0e9,
    net_fraction: 1,
    quantum_efficiency: 1,
    ber: 1.0e-9,
    implementation_db: 0,
    coding_db: 0,
    detector: :homodyne_bpsk
  }
  @policy %{margin_db: 0, jitter: :mean}
  @row %{time_s: 0, range_km: 2000, paa_rad: 0}
  @aperture {:aperture, 0.1, 0.2, 1.5}
  defp prepare(opts \\ []) do
    Optical.prepare(
      Map.merge(@tx, opts[:tx] || %{}),
      Map.merge(@rx, opts[:rx] || %{}),
      Map.merge(@link, opts[:link] || %{}),
      opts[:modes] || [@mode],
      Map.merge(@policy, opts[:policy] || %{})
    )
  end

  defp db(x), do: 10 * :math.log10(x)
  defp lin(x), do: :math.pow(10, x / 10)
  defp at(opts), do: Optical.budget(prepare(opts), @row)

  test "annular worked link, appendix A-15/16, including both pointing conventions" do
    m =
      prepare(
        tx: %{power_w: 30, beam: @aperture, efficiencies: %{optics: 0.8, wavefront: lin(-1.715)}},
        rx: %{
          obscuration: 0.2,
          efficiencies: %{optics: 0.8},
          signal_efficiencies: %{detector: lin(-0.18), tracking: lin(-0.5)}
        }
      )

    row = Optical.budget(m, %{@row | paa_rad: 1.0e-6})
    assert_in_delta row.terms_db.path, -264.198, 0.001
    assert_in_delta row.terms_db.tx_gain, 106.136 - 2.358, 0.001
    assert_in_delta row.terms_db.rx_gain, 106.136 - 0.177, 0.001
    assert_in_delta row.static_loss_db, 0.032067, 0.00002
    assert_in_delta db(row.received_w) + 30, -14.054, 0.002
    stated = Optical.budget(m, %{@row | paa_rad: 2.0e-6})
    assert_in_delta stated.static_loss_db, 0.12845, 0.00002
    assert_in_delta db(stated.received_w) + 30, -14.15, 0.002
    assert_in_delta stated.received_w * 1.0e6, 38.459, 0.02
  end

  test "coherent relay worked example, Tables 1–3, with published far-distance antenna factor" do
    # Choose an equivalent Gaussian for the aggregate, without attributing a physical beam.
    theta = :math.sqrt(0.135 * 0.135 / (2 * lin(-79.67))) / 44_700_000
    p = 17 * 2.8e9 * 6.62607015e-34 * 299_792_458 / 1.55e-6
    assert_in_delta p, 6.10e-9, 0.01e-9

    m =
      prepare(
        tx: %{power_w: 2.5, beam: {:gaussian, theta}, efficiencies: %{path: lin(-0.88)}},
        rx: %{diameter_m: 0.135, efficiencies: %{path: lin(-3.91)}},
        modes: [%{@mode | channel_bps: 2.8e9, detector: {:curve, p}}]
      )

    for {r, loss, margin} <- [{44700, 84.46, 1.67}, {35000, 82.33, 3.79}] do
      row = Optical.budget(m, %{@row | range_km: r})
      assert_in_delta -db(row.received_w / 2.5), loss, 0.006
      assert_in_delta row.margin_db, margin, 0.01
    end
  end

  defp pupil(a, g, x) do
    # Midpoint quadrature in radius and azimuth, independent of the Bessel implementation.
    sum =
      for i <- 0..199, j <- 0..39, reduce: 0.0 do
        acc ->
          r = g + (1 - g) * (i + 0.5) / 200

          acc +
            r * :math.exp(-a * a * r * r) *
              :math.cos(x * r * :math.cos(:math.pi() * (j + 0.5) / 40))
      end

    2 * (1 - g) * sum / 8000
  end

  test "annular main lobe, gain, divergence and cutoff" do
    for {g, a} <- [{0, 1.12}, {0.2, 1.5}, {0.4, 0.5}] do
      m = prepare(tx: %{beam: {:aperture, 0.1, g, a}})
      k = :math.pi() * 0.1 / 1.55e-6
      amp = pupil(a, g, 0)
      assert_in_delta m.terms.tx_gain / (k * k), 2 * a * a * amp * amp, 0.00002

      for i <- 0..50 do
        theta = m.divergence_rad * i / 32
        f = pupil(a, g, k * :math.sin(theta)) / amp

        if f >= 0.1 do
          row = Optical.budget(m, %{@row | paa_rad: theta})
          assert_in_delta row.static_loss_db, -db(f * f), 0.01
          if i == 32, do: assert_in_delta(f, :math.exp(-1), 0.00002)
        end
      end

      assert Optical.budget(m, %{@row | paa_rad: 0.0001}).received_w == 0
    end
  end

  test "peak illumination versus obscuration" do
    for g <- [0, 0.1, 0.2, 0.3, 0.39] do
      {eff, a} =
        Enum.max(
          for i <- 8000..12000 do
            a = i / 10000
            x = :math.exp(-a * a * g * g) - :math.exp(-a * a)
            {2 * x * x / (a * a), a}
          end
        )

      fit = 1.12 - 1.3 * g * g + 2.12 * g * g * g * g
      # At 0.39 the rounded polynomial misses the optimum by 1.05%.
      assert_in_delta fit, a, 0.011 * a
      if g == 0, do: assert_in_delta(eff, 0.8145, 0.0001)
    end
  end

  test "Rice-weighted annular mean against adaptive integration of the pupil and radial density" do
    for {b, s, expected} <- [
          {4, 3, 0.7909475759148226},
          {0, 2, 0.9438584170473606},
          {20, 5, 0.05801723034069818}
        ] do
      r = at(tx: %{beam: @aperture}, link: %{bias_rad: b * 1.0e-6, sigma_rad: s * 1.0e-6})
      assert_in_delta lin(-r.mean_loss_db), expected, 2.0e-6
    end
  end

  test "Rician survival against noncentral chi-square references including small tails and large bias" do
    peak = at([]).on_axis_w

    for {b, r, p} <- [
          {0, 2, :math.exp(-2)},
          {0.5, 1.2, 0.528848869094416},
          {2, 2, 0.6035009606119934},
          {8, 7.8, 0.6039041300684881},
          {1000, 1001, 0.15877620907756684},
          {1, 7, 2.68991862e-9}
        ] do
      s = if b > 100, do: 1.0e-8, else: 1.0e-6
      threshold = peak * :math.exp(-2 * :math.pow(s * r / 1.0e-5, 2))

      x =
        at(
          link: %{sigma_rad: s, bias_rad: s * b, compensation: {:tracking, 1.0e-4, 0}},
          modes: [%{@mode | detector: {:curve, threshold}}]
        )

      assert_in_delta x.fade_probability, p, min(1.0e-9, p * 1.0e-6)
      den = 1.0e-10 + 4 * s * s

      assert_in_delta lin(-x.mean_loss_db),
                      1.0e-10 / den * :math.exp(-2 * s * s * b * b / den),
                      1.0e-12
    end

    x = at(link: %{sigma_rad: 1.0e-6, bias_rad: 1.0e-6}, policy: %{jitter: {:fade, 1.0e-9}})
    assert_in_delta x.allocated_loss_db, -db(:math.exp(-0.02 * 7.1603224 * 7.1603224)), 1.0e-6
  end

  test "compensation range, scale error and fixed preset along the point-ahead direction" do
    for {kind, r} <- [
          {:none, 5},
          {{:fixed, 7.0e-6}, 2},
          {{:tracking, 4.0e-6, 0.25}, 2},
          {{:tracking, 1.0e-5, 0}, 0}
        ] do
      m = prepare(link: %{compensation: kind, bias_rad: 1.0e-6})
      row = Optical.budget(m, %{@row | paa_rad: 5.0e-6})
      assert_in_delta row.residual_rad, r * 1.0e-6, 1.0e-15
      assert_in_delta row.static_loss_db, -db(:math.exp(-0.02 * (r + 1) * (r + 1))), 1.0e-10
    end
  end

  test "disk overlap, Earth bound and signal-only loss" do
    m =
      prepare(
        rx: %{
          bodies: %{earth: 1, sun: {0.004, 2}, moon: {0.0005, 4}},
          background_w: 1.0e-10,
          efficiencies: %{filter: 0.75},
          signal_efficiencies: %{tracking: 0.3}
        }
      )

    assert Optical.columns(m, :ba) == [
             :time_s,
             :range_km,
             :paa_rad,
             :a_sunlit_earth_rad,
             :a_moon_rad,
             :a_sun_rad
           ]

    data = Map.merge(@row, %{a_sun_rad: 0.004, a_moon_rad: 0, a_sunlit_earth_rad: nil})
    r = Optical.budget(m, data, :ba)

    {hit, n} =
      for i <- -250..250, j <- -250..250, i * i + j * j <= 62500, reduce: {0, 0} do
        {hits, total} ->
          {hits + if((i - 1000) * (i - 1000) + j * j <= 1_000_000, do: 1, else: 0), total + 1}
      end

    unit = 0.75 * :math.pi() * 0.05 * 0.05 * 2 * :math.pi() * (1 - :math.cos(0.001))
    assert_in_delta (r.background_w - 1.0e-10) / unit, 1 + 2 * hit / n, 0.001
    earth = Optical.budget(m, %{data | a_sunlit_earth_rad: 0.001}, :ba)
    assert_in_delta (earth.background_w - r.background_w) / unit, 1, 1.0e-9

    clear =
      Optical.budget(m, %{data | a_sunlit_earth_rad: 0.0011, a_moon_rad: 1, a_sun_rad: 1}, :ba)

    assert clear.background_w == 1.0e-10
    assert_in_delta r.received_w / at([]).received_w, 0.75 * 0.3, 1.0e-12
  end

  test "coherent quantum limits, coding and measured curve" do
    for {d, p} <- [homodyne_bpsk: 8.993422, heterodyne_bpsk: 17.986844, dpsk: 20.030119] do
      x = at(modes: [%{@mode | detector: d}])
      assert_in_delta hd(x.modes).photons_per_bit, p, 1.0e-5

      y =
        at(
          modes: [
            %{@mode | detector: d, quantum_efficiency: 0.5, coding_db: 1, implementation_db: 3}
          ]
        )

      assert_in_delta db(y.required_w / x.required_w), db(2) + 2, 1.0e-10
    end

    x =
      at(
        rx: %{background_w: 2.0e-9},
        modes: [%{@mode | detector: {:curve, [{0, 1.0e-9}, {4.0e-9, 3.0e-9}]}}]
      )

    assert_in_delta x.required_w, 2.0e-9, 1.0e-20
  end

  test "APD shot, thermal and combined noise satisfy the independent Q equation" do
    for {gain, k, thermal, dark, bg} <- [
          {1, 0, 0, 0, 0},
          {1, 0, 1.0e-8, 0, 0},
          {12, 0.2, 1.0e-11, 1.0e-9, 2.8e-8}
        ] do
      p = %{
        gain: gain,
        ionization_ratio: k,
        thermal_a_sqrt_hz: thermal,
        dark_a: dark,
        extinction_ratio: 100,
        bandwidth_ratio: 0.7
      }

      row = at(rx: %{background_w: bg}, modes: [%{@mode | detector: {:apd_ook, p}}])
      charge = 1.602176634e-19
      resp = charge * gain / prepare().photon_j
      f = k * gain + (1 - k) * (2 - 1 / gain)
      low = 2 * row.required_w * resp / 101

      noise = fn i ->
        :math.sqrt(
          0.7e9 * (thermal * thermal + 2 * charge * gain * f * (i + gain * dark + resp * bg))
        )
      end

      q = 99 * low / (noise.(low) + noise.(100 * low))
      assert_in_delta q, 5.997807015, 1.0e-8
    end
  end

  defp poisson(mu) do
    Enum.scan(1..100, :math.exp(-mu), fn i, p -> p * mu / i end)
    |> List.insert_at(0, :math.exp(-mu))
  end

  defp ber(1, b, s) do
    off = poisson(b)
    on = poisson(b + s)
    Enum.min(for k <- 1..80, do: (Enum.sum(Enum.drop(off, k)) + Enum.sum(Enum.take(on, k))) / 2)
  end

  defp ber(4, b, s) do
    # Enumerate exactly zero, one, two or three ties with the pulse slot.
    off = poisson(b)

    correct =
      Enum.with_index(poisson(b + s))
      |> Enum.reduce(0.0, fn {p, i}, acc ->
        lower = Enum.sum(Enum.take(off, i))
        tie = Enum.at(off, i)

        acc +
          p *
            (lower * lower * lower + 1.5 * lower * lower * tie + lower * tie * tie +
               tie * tie * tie / 4)
      end)

    (1 - correct) * 2 / 3
  end

  test "optimal Poisson OOK and random-tie PPM thresholds over varying background" do
    for m <- [1, 4] do
      bits = if m == 1, do: 1, else: 2
      scale = if m == 1, do: 2, else: bits
      slot = bits / (m * 1.0e9)
      energy = prepare().photon_j
      max_bg = 5 * energy / slot
      unit = :math.pi() * 0.05 * 0.05 * 4 * :math.pi() * :math.pow(:math.sin(0.0005), 2)
      mode = %{@mode | detector: {:counting, m, 0}, ber: 1.0e-5}
      model = prepare(rx: %{bodies: %{sun: {0.001, max_bg / unit}}}, modes: [mode])

      for i <- 0..30 do
        x = Optical.budget(model, Map.put(@row, :b_sun_rad, i / 15000))
        b = x.background_w * slot / energy
        signal = hd(x.modes).photons_per_bit * scale
        assert ber(m, b, signal * lin(-0.02)) > mode.ber
        assert ber(m, b, signal * lin(0.02)) < mode.ber
      end

      saturated = at(rx: %{background_w: 7 * max_bg}, modes: [mode])
      assert saturated.required_w == :infinity and saturated.information_rate_bps == 0
    end
  end

  defp pack(xs), do: for(x <- xs, into: <<>>, do: <<x::float-native>>)

  defp scan do
    %{
      count: 3,
      columns: %{
        time_s: pack([0, 10, 20]),
        range_km: pack([1000, 10000, 1000]),
        paa_rad: pack([0, 0, 0])
      },
      windows: [
        %{status: :acquired, start_s: 0, usable_start_s: 1, end_s: 8},
        %{status: :too_short, start_s: 9, usable_start_s: nil, end_s: 11},
        %{status: :retained, start_s: 12, usable_start_s: 12, end_s: 20}
      ]
    }
  end

  test "prepared net ceiling bounds every scheduled segment across detector and pointing models" do
    apd = %{
      gain: 1,
      ionization_ratio: 0,
      thermal_a_sqrt_hz: 0,
      dark_a: 0,
      extinction_ratio: 100,
      bandwidth_ratio: 0.7
    }

    for detector <- [
          :homodyne_bpsk,
          :heterodyne_bpsk,
          :dpsk,
          {:curve, 1.0e-9},
          {:counting, 1, 0},
          {:counting, 4, 0},
          {:apd_ook, apd}
        ],
        compensation <- [:none, {:fixed, 1.0e-6}, {:tracking, 1.0e-4, 0}],
        jitter <- [:mean, {:fade, 0.001}] do
      modes =
        for r <- [1.0e8, 1.0e9, 2.0e9],
            do: %{@mode | channel_bps: r, net_fraction: 0.75, detector: detector}

      m =
        prepare(
          modes: modes,
          link: %{compensation: compensation, sigma_rad: 1.0e-6},
          policy: %{jitter: jitter}
        )

      assert m.max_rate_bps == 1.5e9
      segments = Enum.flat_map(Optical.evaluate(m, scan()).windows, & &1.segments)
      assert segments != []
      for s <- segments, do: assert(s["information_rate_bps"] <= m.max_rate_bps)
    end
  end

  test "adaptive crossings, acquisition, gaps, extrema, packed parity and recorder projection" do
    peak = at([]).on_axis_w * 4

    modes =
      for {rate, loss} <- [{1, 12}, {3, 6}],
          do: %{@mode | channel_bps: rate, detector: {:curve, peak / lin(loss)}}

    m = prepare(modes: modes)
    pass = Optical.evaluate(m, scan(), columns: :all)
    assert pass.windows == Optical.evaluate(m, scan()).windows
    [a, b, c] = pass.windows
    assert_in_delta a.closed_s, 5, 1.0e-12
    assert_in_delta a.supported_bits, 9, 1.0e-12
    assert_in_delta a.availability, 5 / 7, 1.0e-12
    assert_in_delta a.expected_bits, 9, 1.0e-12
    assert_in_delta c.supported_bits, 12, 1.0e-12
    assert b.segments == [] and b.supported_bits == 0 and b.minimum == nil
    assert_in_delta elem(a.minimum, 0), -4, 1.0e-10
    assert elem(a.maximum, 1) == 1
    assert [first, second] = Capacity.recorder_rows(a.segments, "link", "example")
    assert first["rate_bit_s"] == 3 and second["rate_bit_s"] == 1
    assert pass.columns.information_rate_bps == pack([3, 0, 3])
    assert pass.columns.mode_index == pack([1, 0, 1])
  end

  test "invalid times, absent fields, unsorted modes and corrupt lengths fail before returning capacity" do
    m = prepare()

    assert_raise ArgumentError, fn ->
      Optical.evaluate(m, put_in(scan(), [:columns, :time_s], pack([0, 0, 20])))
    end

    assert_raise ArgumentError, fn ->
      Optical.evaluate(m, put_in(scan(), [:columns, :range_km], <<>>))
    end

    assert_raise ArgumentError, fn ->
      Optical.evaluate(m, put_in(scan(), [:columns, :paa_rad], pack([0, -1.0e300, 0])))
    end

    assert_raise ArgumentError, fn -> prepare(modes: [@mode, @mode]) end
    assert_raise ArgumentError, fn -> prepare(rx: %{obscuration: 1}) end
  end

  test "expected delivery integrates the scheduled mode's physical outage only" do
    peak = at([]).on_axis_w * 4
    mode = %{@mode | detector: {:curve, peak * 0.005}}
    m = prepare(modes: [mode], link: %{sigma_rad: 3.0e-6}, policy: %{margin_db: 1})
    [a, _, _] = Optical.evaluate(m, scan()).windows

    # Both endpoints close. Mean success on [1,8] equals success at 4.5 s under linear interpolation.
    p0 = :math.pow(0.005, 1.0e-10 / (4 * 9.0e-12))
    p1 = :math.pow(0.5, 1.0e-10 / (4 * 9.0e-12))
    assert_in_delta a.expected_s, 7 * (1 - 0.55 * p0 - 0.45 * p1), 1.0e-12
    assert_in_delta a.expected_bits, a.expected_s * 1.0e9, 0.0001
  end

  test "solar saturation is local to one detector and reported in windows-only scans" do
    mode = %{@mode | detector: {:counting, 1, 100}}
    m = prepare(rx: %{bodies: %{sun: {0.004, 3000}}}, modes: [mode])
    dark = at(modes: [mode])
    clear = Optical.budget(m, Map.put(@row, :b_sun_rad, 1))
    assert clear == dark
    bright = Optical.budget(m, Map.put(@row, :b_sun_rad, 0))
    assert bright.saturated_mask == 1 and bright.required_w == :infinity
    assert bright.information_rate_bps == 0 and bright.margin_db == -300
    assert hd(bright.modes).saturated
    scan = put_in(scan(), [:columns, :b_sun_rad], pack([1, 0, 1]))
    scan = %{scan | windows: [%{start_s: 0, usable_start_s: 0, end_s: 20, status: :acquired}]}
    [window] = Optical.evaluate(m, scan).windows
    assert window.saturated_samples == 1
    assert Optical.evaluate(m, scan, columns: :all).columns.saturated_mask == pack([0, 1, 0])

    mixed =
      prepare(rx: %{bodies: %{sun: {0.004, 3000}}}, modes: [%{@mode | channel_bps: 1.0e8}, mode])

    result = Optical.budget(mixed, Map.put(@row, :b_sun_rad, 0))
    assert result.saturated_mask == 2 and result.information_rate_bps == 1.0e8

    assert_raise ArgumentError, fn ->
      prepare(modes: [%{@mode | detector: {:counting, 1, 4.0e10}}])
    end
  end

  test "moving residual against independent annular quadrature and noncentral chi-square inversion" do
    opts = [
      tx: %{beam: {:aperture, 0.08, 0.2, 1.1}},
      link: %{sigma_rad: 2.0e-6, compensation: {:fixed, 4.0e-5}},
      policy: %{jitter: {:fade, 0.001}}
    ]

    peak = at(opts).on_axis_w
    m = prepare(Keyword.put(opts, :modes, [%{@mode | detector: {:curve, peak * 0.2}}]))
    # Integrate the squared Hankel amplitude against the radial density
    # up to its first zero. The 20% intensity radius is 7.90620719178 sigma.
    for {b, mean, loss, p} <- [
          {0.03125, 0.956524108766282, 1.3883528306071815, 2.7110458235402633e-14},
          {1.756, 0.8938704272840098, 2.5765960601355364, 8.365831143030781e-10},
          {5.486, 0.47837620713581364, 8.655650381061994, 0.009528129068170204},
          {8.146, 0.18419123943410376, 18.378663623238204, 0.618772062512387},
          {9.74, 0.07569434483511618, 41.65638018193541, 0.9706741130778844},
          {12.51, 0.004907546360443361, 300, 0.9999983699921909},
          {15.31, 8.56034170333586e-6, 300, 0.999999999999953},
          {19.95, 2.2575661048120265e-16, 300, 1.0},
          {22.9, 1.265731762365374e-27, 300, 1.0}
        ] do
      row = Optical.budget(m, %{@row | paa_rad: 4.0e-5 + b * 2.0e-6})
      assert_in_delta lin(-row.mean_loss_db) / mean, 1, 1.0e-6
      assert_in_delta row.allocated_loss_db, loss, 0.001
      assert_in_delta row.fade_probability, p, min(1.0e-9, 1.0e-6 * max(p, 1.0e-9))
    end
  end
end
