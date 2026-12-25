defmodule Orbital.Astro.EarthOrientationRatesTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation, FrameTransform}
  alias EarthOrientation.{Matrix, Model, Parameters, Series, Subdaily, Timeline}
  alias Orbital.Foundation.{Epoch, Frame, Vector3}
  @as2r :math.pi() / 648_000
  @day 86400
  @g Frame.gcrf()
  @i Frame.itrf()

  defp utc(mjd), do: Epoch.new!((mjd - 51544.5) * @day, :utc)
  defp data(name), do: File.read!("test/fixtures/earth_orientation/#{name}.txt")

  # The passive rotation logarithm gives the mean angular velocity over 2h.
  # Using atan2 avoids acos loss near unity and removes the spin's sinc error.
  defp mean(matrix, h) do
    {{a, b, c}, {d, e, f}, {g, i, j}} = Matrix.multiply(matrix.(h), Matrix.transpose(matrix.(-h)))
    v = {f - i, g - c, b - d}
    n = Vector3.norm(v)
    Vector3.scale(v, :math.atan2(n, a + e + j - 1) / (2 * h * n))
  end

  defp check(omega, matrix) do
    fine = mean(matrix, 300)
    coarse = mean(matrix, 600)

    {x, y, z} =
      Vector3.subtract(
        omega,
        Vector3.scale(Vector3.subtract(Vector3.scale(fine, 4), coarse), 1 / 3)
      )

    # ERA range reduction near 150 radians rounds at ~3e-14 radians.
    assert abs(z) < 1.5e-16
    assert abs(x) < 1.0e-18
    assert abs(y) < 1.0e-18
  end

  test "Richardson derivative of the complete position rotation, prepared and direct" do
    {:ok, s} = Series.parse(data("observed_2024"))
    {:ok, tl} = Timeline.prepare(s, utc(60401), utc(60403))
    {:ok, direct} = Timeline.preflight(s, utc(60401), utc(60403), [])

    for source <- [tl, direct], seconds <- [4500, 31500, 76500, 114_300] do
      t = Epoch.add(utc(60401), seconds)
      {:ok, p} = FrameTransform.prepare(@g, @i, t, source)

      check(p.omega, fn dt ->
        {:ok, r} = Timeline.position_at(source, Epoch.add(t, dt), @g)
        Matrix.multiply(r.from_tirs, r.to_tirs)
      end)

      {:ok, r} = Timeline.rotation_at(source, t, @g)
      assert r.omega == p.omega
      {x, v} = EarthOrientation.state(r, {7000, 200, 300}, {1, 2, 3}, :forward)
      {y, u} = FrameTransform.apply(p, {7000, 200, 300}, {1, 2, 3})
      assert Vector3.norm(Vector3.subtract(x, y)) < 4.0e-12
      assert Vector3.norm(Vector3.subtract(v, u)) < 2.0e-15
    end
  end

  test "TEME freezes the poles but uses the same corrected spin as the CIO edge" do
    {:ok, s} = Series.parse(data("observed_2024"))
    {:ok, tl} = Timeline.prepare(s, utc(60401), utc(60403))
    t = utc(60401.25)
    {:ok, p, _} = Timeline.parameters(tl, t)
    {:ok, rotation} = Timeline.rotation_at(tl, t, @g)
    {:ok, edge} = FrameTransform.prepare(@i, Frame.teme(), t, tl)
    assert edge.omega == {0, 0, -rotation.rate}
    assert abs(rotation.rate - 7.292115146706979e-5 * (1 - p.supplied.lod_s / @day)) > 1.0e-14
  end

  test "fixed EOP advances UT1 with LOD and accepts explicit pole rates" do
    t = utc(60402.5)

    inputs = %{
      ut1_utc_s: 0.2,
      xp_arcsec: 0.12,
      yp_arcsec: -0.2,
      dx_mas: 0.5,
      dy_mas: 0.12,
      lod_s: 0.002
    }

    rates = %{xp_rad_s: 1.0e-12, yp_rad_s: -2.0e-12, dx_rad_s: 1.5e-13, dy_rad_s: -1.4e-13}
    {:ok, p} = Parameters.new(inputs, rates)
    {:ok, r} = EarthOrientation.rotation(t, p)

    check(r.omega, fn dt ->
      {:ok, q} =
        Parameters.new(%{
          inputs
          | ut1_utc_s: inputs.ut1_utc_s - dt * inputs.lod_s / @day,
            xp_arcsec: inputs.xp_arcsec + dt * rates.xp_rad_s / @as2r,
            yp_arcsec: inputs.yp_arcsec + dt * rates.yp_rad_s / @as2r,
            dx_mas: inputs.dx_mas + dt * rates.dx_rad_s * 1000 / @as2r,
            dy_mas: inputs.dy_mas + dt * rates.dy_rad_s * 1000 / @as2r
        })

      {:ok, a} = EarthOrientation.position_rotation(Epoch.add(t, dt), q, :exact)
      Matrix.multiply(a.from_tirs, a.to_tirs)
    end)

    assert {:error, _} = Parameters.new(inputs, %{xp_rad_s: :invalid})
  end

  test "right and terminal left derivatives, and observed-only support" do
    {:ok, s} = Series.parse(data("observed_2024"), subdaily: [])
    t = utc(60401)

    sample = fn dt ->
      {:ok, p, _} = Series.sample(s, Epoch.add(t, dt))
      p
    end

    for sign <- [-1, 1] do
      a = sample.(0)
      b = sample.(sign * 10)
      c = sample.(sign * 20)

      slope = fn key ->
        sign * (4 * (b.supplied[key] - a.supplied[key]) - (c.supplied[key] - a.supplied[key])) /
          20
      end

      rate = if sign == 1, do: a, else: sample.(-0.001)
      assert_in_delta rate.ut1_rate, slope.(:ut1_utc_s), 4.0e-15
      assert_in_delta elem(rate.pole_rates, 0), slope.(:xp_arcsec) * @as2r, 1.0e-20
    end

    assert abs(sample.(0).ut1_rate - sample.(-0.001).ut1_rate) > 1.0e-12
    {:ok, _, e} = Series.sample(s, utc(s.last_mjd))
    assert e.rate_stencil.first_mjd == s.last_mjd - 1
    assert e.rate_stencil.ut1 == :linear
    {:ok, p} = Series.parse(data("prediction"))
    {:ok, _, allow} = Series.sample(p, utc(61368), :allow)
    {:ok, _, observed} = Series.sample(p, utc(61368), :reject)
    assert allow.rate_stencil.first_mjd == 61368
    assert observed.rate_stencil.first_mjd == 61367
    assert {:error, {:observed_eop_required, _}} = Series.sample(p, utc(61368.5), :reject)
  end

  test "correction policy and deltas survive sampling, evidence and UT1 inversion" do
    bytes = data("leap")
    {:ok, raw} = Series.parse(bytes, subdaily: [])

    assert {:error, :invalid_subdaily_components} =
             Series.parse(bytes, subdaily: [:ocean_tides, :ocean_tides])

    for components <- [[], Subdaily.default(), [:ut1_libration | Subdaily.default()]] do
      {:ok, s} = Series.parse(bytes, subdaily: components)
      assert Timeline.describe(s).subdaily == Subdaily.describe(components)

      for day <- [57751, 57753.5, 57754, 57756] do
        t = utc(day)
        {:ok, p, e} = Series.sample(s, t)
        {:ok, b, _} = Series.sample(raw, t)
        assert_in_delta p.supplied.ut1_utc_s - b.supplied.ut1_utc_s, e.corrections.ut1_s, 1.0e-15

        assert_in_delta p.supplied.xp_arcsec - b.supplied.xp_arcsec,
                        e.corrections.xp_arcsec,
                        1.0e-15

        assert_in_delta e.rates.effective_lod_s,
                        -@day * (b.ut1_rate + e.corrections.ut1_s_s),
                        1.0e-15

        ut = Epoch.convert!(t, :ut1, Parameters.time_options(p))
        assert {:ok, tai} = Series.to_tai(s, ut)
        assert {:ok, ^p, _} = Series.sample(s, ut)
        assert abs(Epoch.diff(tai, Epoch.convert!(t, :tai))) < 1.0e-10
      end
    end
  end

  test "angular rate contributions resolve at low and geostationary radii" do
    {:ok, s} = Series.parse(data("observed_2024"), subdaily: [])

    samples =
      for i <- 0..((s.last_mjd - s.first_mjd) * 4 - 1) do
        t = utc(s.first_mjd + 0.125 + i / 4)
        {:ok, p, _} = Series.sample(s, t)
        {x, y, dx, dy} = p.pole_rates
        tt = Epoch.to_seconds(Epoch.convert!(t, :tt))
        {_, cip} = Model.xys_rates(tt)
        {_, {cx, cy, u}} = Subdaily.evaluate(Subdaily.default(), tt)

        [
          Vector3.norm(cip),
          Vector3.norm({x, y, 0}),
          Vector3.norm({dx, dy, 0}),
          Vector3.norm({cx, cy, 0}) * @as2r,
          abs(p.ut1_rate + p.supplied.lod_s / @day) * 7.292115e-5,
          abs(u) * 7.292115e-5,
          abs(Model.sp(Model.centuries(1)))
        ]
      end

    maxima = Enum.zip_with(samples, &Enum.max/1)

    for {rate, expected} <-
          Enum.zip(maxima, [
            7.846e-12,
            2.063e-13,
            1.374e-14,
            4.053e-13,
            5.354e-14,
            4.289e-13,
            7.221e-20
          ]),
        radius <- [7000, 42164] do
      speed = rate * radius * 1.0e6
      assert_in_delta speed, expected * radius * 1.0e6, speed * 0.001
    end
  end
end
