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
    {:ok, passes} = access(r.trajectory, site(5), window_margins: {r, 3})
    [w | _] = passes
    m = w.metadata.window_margins
    assert m.start.sigma_s > 0 and m.end.sigma_s > 0
    assert m.inner.starts_at_s > w.starts_at.seconds_since_j2000
    assert m.widened.ends_at_s > w.ends_at.seconds_since_j2000
    {:ok, eclipses} = Products.eclipse(r.trajectory, window_margins: {r, 3})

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
        &(&1.starts_at.seconds_since_j2000 > 0 and &1.ends_at.seconds_since_j2000 < 6000)
      )

  defp epochs(e), do: [e.starts_at.seconds_since_j2000, e.ends_at.seconds_since_j2000]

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

        IO.inspect({scale, mean.epoch.seconds_since_j2000, ratios, corr},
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
    opts = [window_margins: {r, 3}]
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
    assert grazing_peak.existence_uncertain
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
end
