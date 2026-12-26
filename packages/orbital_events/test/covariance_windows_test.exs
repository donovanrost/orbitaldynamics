defmodule Orbital.Events.CovarianceWindowsTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.{AccessGeometry, Scenario, StateCovariance}
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Events.Events.Products
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector, SurfaceSite}
  @forces [{Numerical.Gravity, [degree: 2]}, {AtmosphericDrag, []}]
  @dense {Numerical.DOP853, [max_step_s: 60, retain_steps: 4096]}
  @plain {Numerical.DOP853, [max_step_s: 60]}

  defp setup_arc(duration, step, scale) do
    state =
      StateVector.new!({6900, 0, 0}, {0, 7.6, 0}, Epoch.new!(0), Frame.earth_inertial_j2000())

    s =
      Scenario.new!(:leo, Spacecraft.new!(:craft, 100, area_m2: 1, drag_coefficient: 2.2), state,
        duration_s: duration,
        output_step_s: step
      )

    g =
      Matrix.diagonal([0.010, 0.010, 0.010, 0.000010, 0.000010, 0.000010])
      |> List.update_at(1, &List.replace_at(&1, 0, 0.003))
      |> Enum.map(fn row -> Enum.map(row, &(&1 * scale)) end)

    {:ok, c} = StateCovariance.new(state, {:factor, g})
    {:ok, r} = Numerical.propagate_covariance(s, @forces, @dense, c)
    {s, c, r}
  end

  defp sample(s, c) do
    delta = Matrix.mv(c.factor, for(_ <- 1..6, do: :rand.normal()))
    {dr, dv} = Enum.split(delta, 3)
    st = s.initial_state

    %{
      s
      | initial_state: %{
          st
          | position_km: add(st.position_km, dr),
            velocity_km_s: add(st.velocity_km_s, dv)
        }
    }
  end

  defp add(vec, d), do: Tuple.to_list(vec) |> Matrix.plus(d) |> List.to_tuple()
  defp vector(s), do: Tuple.to_list(s.position_km) ++ Tuple.to_list(s.velocity_km_s)

  defp std(xs) do
    n = length(xs)
    avg = Enum.sum(xs) / n
    :math.sqrt(Enum.sum(Enum.map(xs, &((&1 - avg) ** 2))) / (n - 1))
  end

  test "surface and finite-Sun products project a dense covariance at the roots" do
    {_, _, r} = setup_arc(6000, 60, 1)
    {:ok, passes} = access(r.trajectory, site(5), window_margins: [covariance: r, k: 3])
    [w | _] = passes
    m = w.metadata.window_margins
    assert m.start.sigma_s > 0 and m.end.sigma_s > 0
    assert m.inner.starts_at_s > Epoch.to_seconds(w.starts_at)
    assert m.widened.ends_at_s > Epoch.to_seconds(w.ends_at)
    {:ok, eclipses} = Products.eclipse(r.trajectory, window_margins: [covariance: r, k: 3])

    assert Enum.any?(eclipses, fn e ->
             e.metadata.window_margins[:start][:sigma_s] > 0 and
               is_number(e.metadata.window_margins[:start][:sigma_s])
           end)
  end

  defp site(lat), do: SurfaceSite.new!(:station, lat, 75, minimum_elevation_deg: 1)

  defp access(tr, site, opts),
    do: Products.access(tr, [ground_station: site, earth_orientation: :synthetic] ++ opts)

  defp regular(events),
    do:
      Enum.find(
        events,
        &(Epoch.to_seconds(&1.starts_at) > 0 and Epoch.to_seconds(&1.ends_at) < 6000)
      )

  defp epochs(e), do: [Epoch.to_seconds(e.starts_at), Epoch.to_seconds(e.ends_at)]

  test "position gradients converge against analytic elevation and finite-Sun contact rates" do
    {s, _, _} = setup_arc(60, 30, 1)
    st = s.initial_state
    site = AccessGeometry.site(SurfaceSite.new!(:site, 0, 0), s.central_body)
    g = fn state -> AccessGeometry.elevation(state, site, :synthetic) end

    for horizontal <- [40, 3000], h <- [0.01, 0.001] do
      rise = 500
      pos = %{st | position_km: {elem(elem(site, 1), 0) + rise, horizontal, 0}}
      {:ok, {x, y, z}} = Orbital.Events.WindowMargins.position_gradient(pos, g, h)
      scale = 180 / :math.pi() / (horizontal ** 2 + rise ** 2)
      assert_in_delta x, horizontal * scale, 1.0e-8
      assert_in_delta y, -rise * scale, 1.0e-8
      assert_in_delta z, 0, 1.0e-8
    end

    alias Orbital.Astro.Environment.Shadow
    sun = %{st | position_km: {149_597_870.7, 0, 0}, velocity_km_s: {0, 0, 0}}
    earth = %{st | position_km: {0, 0, 0}, velocity_km_s: {0, 0, 0}}
    radius = s.central_body.equatorial_radius_km

    margin = fn state ->
      with {:ok, {outer, _, _}} <-
             Shadow.contact_margins(
               state.position_km,
               sun.position_km,
               {earth.position_km, radius}
             ),
           do: {:ok, outer}
    end

    at = fn y -> margin.(%{st | position_km: {-3000, y, 0}}) end
    {:ok, a} = at.(6300)
    {:ok, b} = at.(6500)

    {:ok, _, _, y, _, _, _} =
      Orbital.Foundation.BracketedRoot.solve(at, {6300, a}, {6500, b}, %{
        root_tolerance_s: 1.0e-8,
        root_max_iterations: 64
      })

    for h <- [0.01, 0.001], i <- 0..2 do
      observer = %{st | position_km: {-3000, y, 0}, velocity_km_s: put_elem({0, 0, 0}, i, 1)}
      {:ok, grad} = Orbital.Events.WindowMargins.position_gradient(observer, margin, h)
      {:ok, analytic} = Shadow.geometry_states(observer, sun, 695_700, earth, radius)
      assert_in_delta elem(grad, i), analytic.outer_rate, 1.0e-11
    end
  end

  test "analytic projections agree with independent spatial differences and reject singularities" do
    alias Orbital.Astro.Environment.Shadow
    alias Orbital.Events.WindowMargins
    {s, _, _} = setup_arc(60, 30, 1)
    st = s.initial_state
    sun = {149_597_870.7, 0, 0}
    body = {{0, 0, 0}, s.central_body.equatorial_radius_km}
    ground = AccessGeometry.site(SurfaceSite.new!(:site, 0, 0), s.central_body)

    assert {:error, :undefined_gradient} =
             AccessGeometry.elevation_gradient(st, ground, :synthetic)

    # Equal apparent radii on the same ray put both inner branches at zero.
    for j <- [1, 2] do
      assert {:error, :undefined_gradient} =
               Shadow.contact_gradient(
                 {0, 0, 0},
                 {139_140_000, 0, 0},
                 {{1_000_000, 0, 0}, 5000},
                 j
               )
    end

    :rand.seed(:exsss, {55, 17, 24})

    for _ <- 1..40 do
      state = %{
        st
        | position_km:
            {14_000 * :rand.uniform() - 7000, 6800 + :rand.uniform() * 500,
             1000 * :rand.uniform()},
          epoch: Epoch.new!(10000 * :rand.uniform())
      }

      {:ok, e, grad} = AccessGeometry.elevation_gradient(state, ground, :synthetic)
      g = &AccessGeometry.elevation(&1, ground, :synthetic)
      assert {:ok, ^e} = g.(state)
      {:ok, fd} = WindowMargins.position_gradient(state, g)
      for i <- 0..2, do: assert_in_delta(elem(grad, i), elem(fd, i), 1.0e-9)

      for j <- 0..2 do
        {:ok, v, grad} = Shadow.contact_gradient(state.position_km, sun, body, j)

        g = fn x ->
          {:ok, values} = Shadow.contact_margins(x.position_km, sun, body)
          {:ok, elem(values, j)}
        end

        assert {:ok, ^v} = g.(state)
        {:ok, fd} = WindowMargins.position_gradient(state, g)
        for i <- 0..2, do: assert_in_delta(elem(grad, i), elem(fd, i), 2.0e-12)
      end
    end
  end

  test "elevation gradient rotates back through timelines, frame transforms and cached samples" do
    alias Orbital.Astro.FrameTransform.Context
    {s, _, _} = setup_arc(60, 30, 1)
    state = s.initial_state
    constants = AccessGeometry.site(site(5), s.central_body)
    {:ok, timeline} = AccessGeometry.for_states(:nominal, [state])
    {:ok, samples} = AccessGeometry.prepare_samples(timeline, [state])

    for source <- [timeline, {Frame.itrf(), %Context{earth: timeline}}, samples] do
      g = &AccessGeometry.elevation(&1, constants, source)
      assert {:ok, e, grad} = AccessGeometry.elevation_gradient(state, constants, source)
      assert {:ok, ^e} = g.(state)
      assert {:ok, fd} = Orbital.Events.WindowMargins.position_gradient(state, g)
      for i <- 0..2, do: assert_in_delta(elem(grad, i), elem(fd, i), 1.0e-9)
    end
  end

  test "station batch preserves evidence, order, duplicate IDs and individual errors" do
    {_, _, r} = setup_arc(1800, 30, 1)
    stations = [site(5), site(23), site(5)]

    for margins <- [nil, [covariance: r], [covariance: r, near_miss: {:margin, 90}], [k: -1]] do
      opts = [earth_orientation: :synthetic, window_margins: margins]
      expected = Enum.map(stations, &Products.access(r.trajectory, [ground_station: &1] ++ opts))
      assert Products.access_many(r.trajectory, stations, opts) === expected
    end
  end

  test "a near miss is distinct from a sub-cadence pass and the default list is unchanged" do
    {s, _, r} = setup_arc(1800, 30, 1)
    tr = r.trajectory
    {:ok, [event]} = access(tr, site(7), window_margins: [covariance: r])
    p = event.metadata.window_margins.peak
    assert p.tier == :assured
    station = fn z -> %{site(7) | minimum_elevation_deg: 1 + p.margin - z * p.sigma} end
    opts = fn band -> [window_margins: [covariance: r, near_miss: band]] end
    assert {:ok, []} = access(tr, station.(0.5), [])
    assert {:ok, %{windows: [w], near_misses: []}} = access(tr, station.(0.5), opts.({:sigma, 3}))
    assert w.metadata.recovered == :sub_cadence
    assert w.metadata.window_margins.peak.tier == :uncertain
    assert w.metadata.window_margins.start.sigma_s > 0

    assert {:ok, %{windows: [], near_misses: [miss]}} =
             access(tr, station.(-1), opts.({:sigma, 2}))

    assert miss.window_margins.peak.tier == :near_miss
    assert_in_delta miss.window_margins.peak.existence_probability, 0.15865525, 1.0e-5
    assert {:ok, %{near_misses: []}} = access(tr, station.(-1), opts.({:margin, p.sigma / 2}))

    assert {:ok, %{near_misses: [^miss]}} =
             access(tr, station.(-1), opts.({:margin, p.sigma * 2}))

    assert {:ok, %{near_misses: [target]}} =
             Products.visibility(
               tr,
               [target: station.(-1), earth_orientation: :synthetic] ++ opts.({:sigma, 2})
             )

    assert target.window_margins == miss.window_margins
    assert {:error, :invalid_window_margins} = access(tr, station.(0), window_margins: {r, 3})
    assert {:error, :invalid_window_margins} = access(tr, station.(0), opts.({:margin, -1}))

    for detector <- [
          Orbital.Events.EventDetectors.AccessWindows,
          Orbital.Events.EventDetectors.TargetVisibility
        ] do
      assert {:error, :unsupported_near_miss} = detector.detect(tr, opts.({:sigma, 3}))
    end

    {:ok, reference} = refined_peak_pass(tr, station.(0.5), p.epoch_s, s.central_body)
    assert_in_delta Epoch.diff(w.starts_at, reference.starts_at), 0, 2.0e-6
    assert_in_delta Epoch.diff(w.ends_at, reference.ends_at), 0, 2.0e-6
  end

  test "repeated passes stay ordered and process noise uses the local transition" do
    {s, c, _} = setup_arc(12000, 60, 1)

    {:ok, r} =
      Numerical.propagate_covariance(s, @forces, @dense, c,
        process_noise: {:snc, [frame: :ric, psd: {1.0e-12, 2.0e-12, 1.0e-12}]}
      )

    opts = [window_margins: [covariance: r, near_miss: {:margin, 20}]]
    station = %{site(7) | minimum_elevation_deg: 31}
    assert {:ok, %{near_misses: misses} = report} = access(r.trajectory, station, opts)
    assert length(misses) >= 2
    assert Enum.sort_by(misses, & &1.window_margins.peak.epoch_s) == misses
    assert {:ok, ^report} = access(r.trajectory, station, opts)
    assert Enum.all?(misses, & &1.window_margins.validity.noise_frozen)
    assert Enum.any?(misses, &(&1.window_margins.validity.linear_gaussian == :valid))
  end

  @tag :integration
  @tag timeout: :infinity
  test "full nonlinear draws recover Cartesian/RTN dispersion and quantify the large-seed limit" do
    for {scale, n} <- [{1, 2000}, {10, 256}, {100, 256}, {1000, 256}] do
      :rand.seed(:exsss, {486, 121, 814})
      {s, c, r} = setup_arc(86400, 21600, scale)

      draws =
        for _ <- 1..n do
          {:ok, tr} = Numerical.propagate(sample(s, c), @forces, @plain)

          for {x, mean} <- Enum.zip(tr.states, r.trajectory.states) do
            {:ok, axes} = Orbital.Astro.LocalOrbitalFrame.prepare(mean, :rtn, :inertial)
            d = Matrix.sub(vector(x), vector(mean))
            {a, b} = Enum.split(d, 3)

            {p, v} =
              Orbital.Astro.LocalOrbitalFrame.to_local(axes, List.to_tuple(a), List.to_tuple(b))

            Tuple.to_list(p) ++ Tuple.to_list(v)
          end
        end

      for {rows, {mean, cov}} <-
            Enum.zip(Matrix.transpose(draws), Enum.zip(r.trajectory.states, r.covariances)) do
        {:ok, local} = StateCovariance.to_local(cov, mean, :rtn, :inertial, nil)
        columns = Matrix.transpose(rows)
        avg = Enum.map(columns, &(Enum.sum(&1) / n))
        centered = Enum.map(rows, &Matrix.sub(&1, avg))

        empirical =
          Matrix.transpose(centered)
          |> Matrix.covariance()
          |> Enum.map(fn row -> Enum.map(row, &(&1 / (n - 1))) end)

        predicted = StateCovariance.matrix(local)

        ratios =
          Enum.zip_with(Matrix.diag(empirical), Matrix.diag(predicted), &:math.sqrt(&1 / &2))

        corr =
          Enum.zip_with(
            List.flatten(Matrix.correlation(empirical)),
            List.flatten(Matrix.correlation(predicted)),
            &abs(&1 - &2)
          )
          |> Enum.max()

        IO.inspect({scale, Epoch.to_seconds(mean.epoch), ratios, corr},
          label: "MC RTN sigma ratios, max correlation discrepancy"
        )

        if scale == 1 do
          assert Enum.all?(ratios, &(abs(&1 - 1) < 0.05))
          assert corr < 0.07
        end
      end
    end
  end

  @tag :integration
  @tag timeout: :infinity
  test "re-rooted LEO passes and eclipses match marginal boundary timing sigma" do
    for seed <- [{394, 121, 621}, {913, 524, 73}], do: check_timing(seed)
  end

  defp check_timing(seed) do
    :rand.seed(:exsss, seed)
    {s, c, r} = setup_arc(6000, 30, 1)
    opts = [window_margins: [covariance: r, k: 3]]
    sites = [site(7), site(0.5)]

    nominal =
      for station <- sites do
        {:ok, ws} = access(r.trajectory, station, opts)
        regular(ws)
      end

    {:ok, es} = Products.eclipse(r.trajectory, opts)
    eclipse = regular(es)
    [regular_pass | _] = nominal
    peak = regular_pass.metadata.window_margins.peak

    grazing = %{
      hd(sites)
      | minimum_elevation_deg: hd(sites).minimum_elevation_deg + peak.margin - 0.5 * peak.sigma
    }

    {:ok, grazing_event} = refined_peak_pass(r.trajectory, grazing, peak.epoch_s, s.central_body)

    {:ok, [annotated]} =
      Orbital.Events.WindowMargins.ground(
        [grazing_event],
        r.trajectory,
        opts,
        grazing,
        AccessGeometry.site(grazing, s.central_body),
        :synthetic
      )

    grazing_peak = annotated.metadata.window_margins.peak
    assert grazing_peak.tier == :uncertain
    assert_in_delta grazing_peak.margin_in_sigmas, 0.5, 0.001
    n = 600

    draws =
      for _ <- 1..n do
        {:ok, tr} = Numerical.propagate(sample(s, c), @forces, @dense)

        times =
          for station <- sites do
            {:ok, ws} = access(tr, station, [])
            epochs(regular(ws))
          end

        {:ok, es} = Products.eclipse(tr, [])

        {List.flatten(times ++ [epochs(regular(es))]),
         refined_peak_pass(tr, grazing, peak.epoch_s, s.central_body)}
      end

    sigmas =
      for event <- nominal ++ [eclipse],
          edge <- [:start, :end],
          do: event.metadata.window_margins[edge].sigma_s

    ratios =
      draws
      |> Enum.map(&elem(&1, 0))
      |> Matrix.transpose()
      |> Enum.map(&std/1)
      |> Enum.zip_with(sigmas, &(&1 / &2))

    p = 0.5 * :math.erfc(grazing_peak.margin_in_sigmas / :math.sqrt(2))
    lost = Enum.count(draws, fn {_, v} -> v == :absent end) / n

    IO.inspect({ratios, lost, p},
      label: "MC timing ratios, observed and predicted lost-pass fractions"
    )

    assert Enum.all?(ratios, &(abs(&1 - 1) < 0.1))
    assert abs(lost - p) < 3 * :math.sqrt(p * (1 - p) / n)
  end

  defp refined_peak_pass(tr, station, near, body) do
    site = AccessGeometry.site(station, body)
    dense = tr.assumptions.dense_ephemeris

    value = fn t ->
      {:ok, s} = Numerical.DenseEphemeris.at(dense, t)
      {:ok, e} = AccessGeometry.elevation(s, site, :synthetic)
      {:ok, e - station.minimum_elevation_deg}
    end

    at = fn t -> with {:ok, v} <- value.(t), do: {:ok, {-v, t}} end

    {:ok, {neg, t}} =
      Orbital.Foundation.BracketedRoot.interior_minimum(at, near - 60, near + 60, :refine)

    if neg >= 0 do
      :absent
    else
      [left, right] =
        for bound <- [near - 60, near + 60] do
          {:ok, v} = value.(bound)

          {:ok, _, _, root, _, _, _} =
            Orbital.Foundation.BracketedRoot.solve(value, {t, -neg}, {bound, v}, %{
              root_tolerance_s: 1.0e-6,
              root_max_iterations: 64
            })

          Epoch.new!(root, dense.final.epoch.scale)
        end

      {:ok, %{starts_at: left, ends_at: right, metadata: %{}}}
    end
  end

  alias Orbital.Astro.Environment.{Shadow, TabulatedSun}
  alias Orbital.Events.EventSearch.Source
  alias Orbital.Foundation.{BracketedRoot, Pointing, Vector3}

  @tag :integration
  @tag :window_probability
  @tag timeout: :infinity
  test "independent nonlinear arcs validate grazing probability and conditional median" do
    for {scale, seed} <- [{1, {394, 121, 621}}, {100, {913, 524, 73}}] do
      :rand.seed(:exsss, seed)
      {s, c, r} = setup_arc(1800, 30, scale)

      cases =
        if scale == 1 do
          for {kind, zs} <- [
                access: [-2, -1, -0.5, 0, 0.5, 1, 2],
                any_obscuration: [-1, 0, 1],
                umbra: [-1, 0, 1],
                fov: [-1, 0, 1]
              ],
              z <- zs,
              do: calibrated(kind, z, s, r)
        else
          [calibrated(:cusp, -1, s, r)]
        end

      draws =
        for _ <- 1..1000 do
          {:ok, tr} = Numerical.propagate(sample(s, c), @forces, @dense)
          for {_, _, g, _} <- cases, do: observed_span(tr, g)
        end

      for {{kind, z, _, m}, spans} <- Enum.zip(cases, Matrix.transpose(draws)) do
        xs = Enum.sort(Enum.filter(spans, &is_number/1))
        n = length(xs)
        # Bonferroni over 17 probability and 16 median comparisons.
        tail = 0.01 / (2 * 33)
        {lo, hi} = cp(n, 1000, tail)
        p = m.peak.existence_probability
        i = Enum.find(0..div(n, 2), fn j -> binomial(n, j, 0.5) > tail end)
        interval = if i && i > 0, do: {Enum.at(xs, i - 1), Enum.at(xs, -i)}

        IO.inspect({kind, z, n, lo, p, hi, m.validity[:eta], m.span.median_s, interval},
          label: "grazing",
          width: 240
        )

        assert_in_delta m.peak.margin_in_sigmas, z, 0.001

        if kind == :cusp do
          assert m.validity.linear_gaussian == :nonlinear
          assert p < lo or p > hi
        else
          assert m.validity.linear_gaussian == :valid
          assert lo <= p and p <= hi

          if interval do
            {a, b} = interval
            assert a <= m.span.median_s and m.span.median_s <= b
          end
        end
      end
    end
  end

  defp calibrated(kind, z, s, r) do
    {a, b} =
      case kind do
        :access -> {20, 35}
        :cusp -> {89.5, 89.999}
        :fov -> {5, 20}
        _ -> {1.0, 1.35}
      end

    residual = fn x ->
      {g, _} = geometry(kind, x, s, r)
      {v, t} = observed_peak(r.trajectory, g)
      {:ok, st} = Numerical.DenseEphemeris.at(r.trajectory.assumptions.dense_ephemeris, t)
      {:ok, grad} = Orbital.Events.WindowMargins.position_gradient(st, g)
      {:ok, c} = Numerical.covariance_at(r, t)
      {:ok, v - z * StateCovariance.position_sigma(c, grad)}
    end

    {:ok, l} = residual.(a)
    {:ok, h} = residual.(b)

    {:ok, _, _, x, _, _, _} =
      BracketedRoot.solve(residual, {a, l}, {b, h}, %{
        root_tolerance_s: 1.0e-13,
        root_max_iterations: 80
      })

    {g, product} = geometry(kind, x, s, r)
    {:ok, report} = product.(window_margins: [covariance: r, near_miss: {:sigma, 3}])

    rows =
      if kind in [:umbra, :any_obscuration] do
        Enum.filter(
          Enum.flat_map(report.windows, & &1.metadata.contacts) ++ report.near_misses,
          &(&1.regime == kind)
        )
      else
        Enum.map(report.windows, & &1.metadata) ++ report.near_misses
      end

    [row] = rows
    compare_search(r, g, row.window_margins)
    {kind, z, g, row.window_margins}
  end

  # Independent finite-difference direction and full-basin search, including
  # the nonlinear control. These calibration arcs have one isolated maximum.
  defp compare_search(r, g, %{peak: peak, validity: validity}) do
    alias Orbital.Events.WindowMargins
    alias WindowMargins.Validity
    t = peak.epoch_s
    {:ok, st} = Numerical.DenseEphemeris.at(r.trajectory.assumptions.dense_ephemeris, t)
    {:ok, grad} = WindowMargins.position_gradient(st, g)
    {:ok, c} = Numerical.covariance_at(r, t)
    sigma = StateCovariance.position_sigma(c, grad)
    weights = Matrix.mv(Matrix.transpose(Enum.take(c.factor, 3)), Tuple.to_list(grad))
    dx = Matrix.mv(r.seed.factor, Enum.map(weights, &(&1 * validity.k / sigma)))
    ctx = %{arc: r, g: g, validity: validity, peaks: [{t - 15, t + 15, t, peak.margin}]}
    bounds = {0, r.duration}
    step = validity.k * sigma
    assert {:ok, reference, :search} = Validity.search(ctx, peak, dx, bounds, step)
    assert {:ok, eta, method} = Validity.estimate(ctx, peak, dx, bounds, step)
    assert_in_delta eta, reference, 1.0e-6
    assert_in_delta validity.eta, reference, 1.0e-6
    assert reference <= validity.max_nonlinearity == (validity.linear_gaussian == :valid)
    method
  end

  test "local peak verification accepts a smooth pass and falls back near the decision threshold" do
    {s, _, r} = setup_arc(1800, 30, 1)
    {g, product} = geometry(:access, 20, s, r)
    {:ok, [event]} = product.(window_margins: [covariance: r])
    m = event.metadata.window_margins
    assert compare_search(r, g, m) == :local

    assert compare_search(r, g, put_in(m.validity.max_nonlinearity, m.validity.eta + 5.0e-7)) ==
             :search
  end

  defp geometry(kind, x, s, r) when kind in [:access, :cusp] do
    station = %{site(if(kind == :access, do: 7, else: 0.01)) | minimum_elevation_deg: x}
    site = AccessGeometry.site(station, s.central_body)

    g = fn st ->
      with {:ok, v} <- AccessGeometry.elevation(st, site, :synthetic), do: {:ok, v - x}
    end

    {g, &access(r.trajectory, station, &1)}
  end

  defp geometry(:fov, x, s, r) do
    st = s.initial_state
    axis = direction(0.2)

    target =
      Source.new!(
        fn t ->
          {:ok,
           %{
             st
             | position_km: {0, 0, 0},
               velocity_km_s: {0, 0, 0},
               epoch: Epoch.new!(t, st.epoch.scale)
           }}
        end,
        st.epoch,
        List.last(r.trajectory.states).epoch,
        st.frame,
        %{}
      )

    pose = Pointing.new!(st.frame, {1, 0, 0, 0})

    opts = [
      target: target,
      pose_at: fn _ -> {:ok, pose} end,
      boresight_body: axis,
      half_angle_deg: x
    ]

    g = fn st ->
      pos = st.position_km
      {:ok, -Vector3.dot(pos, axis) / Vector3.norm(pos) - :math.cos(x * :math.pi() / 180)}
    end

    {g, &Products.field_of_view(r.trajectory, opts ++ &1)}
  end

  defp geometry(kind, x, s, r) do
    sun = Vector3.scale(direction(x), 149_597_870.7)

    table = %TabulatedSun{
      samples: {{-1000, sun}, {3000, sun}},
      lo: -1000,
      hi: 3000,
      identity: "constant"
    }

    body = {{0, 0, 0}, s.central_body.equatorial_radius_km}

    g = fn st ->
      {:ok, m} = Shadow.contact_margins(st.position_km, sun, body)
      {:ok, -elem(m, if(kind == :umbra, do: 1, else: 0))}
    end

    {g, &Products.eclipse(r.trajectory, [sun: table] ++ &1)}
  end

  defp direction(x),
    do: {-:math.cos(1.4) * :math.cos(x), -:math.sin(1.4) * :math.cos(x), :math.sin(x)}

  defp observed_peak(tr, g) do
    at = fn t ->
      {:ok, st} = Numerical.DenseEphemeris.at(tr.assumptions.dense_ephemeris, t)
      {:ok, v} = g.(st)
      {:ok, {-v, t}}
    end

    {:ok, {neg, t}} = BracketedRoot.interior_minimum(at, 1050, 1500, :refine)
    {-neg, t}
  end

  defp observed_span(tr, g) do
    {v, t} = observed_peak(tr, g)

    if v > 0 do
      f = fn u ->
        with {:ok, st} <- Numerical.DenseEphemeris.at(tr.assumptions.dense_ephemeris, u),
             do: g.(st)
      end

      [a, b] =
        for x <- [1050, 1500] do
          {:ok, y} = f.(x)

          {:ok, _, _, root, _, _, _} =
            BracketedRoot.solve(f, {t, v}, {x, y}, %{
              root_tolerance_s: 1.0e-6,
              root_max_iterations: 64
            })

          root
        end

      b - a
    end
  end

  # Invert the two exact binomial tails. The fixed n <= 1000 keeps
  # the initial mass representable on the smaller-p side.
  defp cp(k, n, tail) do
    lower = fn count ->
      if count == 0 do
        0.0
      else
        {a, b} =
          Enum.reduce(1..52, {0.0, 1.0}, fn _, {a, b} ->
            p = (a + b) / 2
            if binomial(n, count - 1, p) > 1 - tail, do: {p, b}, else: {a, p}
          end)

        (a + b) / 2
      end
    end

    {lower.(k), 1 - lower.(n - k)}
  end

  defp binomial(n, k, p) when p > 0.5, do: 1 - binomial(n, n - k - 1, 1 - p)

  defp binomial(n, k, p) do
    mass = :math.pow(1 - p, n)

    {_, sum} =
      Enum.reduce(1..k//1, {mass, mass}, fn j, {last, sum} ->
        next = last * (n - j + 1) / j * p / (1 - p)
        {next, sum + next}
      end)

    sum
  end
end
