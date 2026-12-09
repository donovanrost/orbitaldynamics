defmodule Orbital.Astro.LocalFramesTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{LocalOrbitalFrame, Topocentric}
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.{StateVector, Frame, Epoch, Vector3}
  alias Vector3, as: V
  defp close(a, b, tol), do: assert(V.norm(V.subtract(a, b)) < tol)
  defp chief, do: StateVector.new!({7000, 0, 0}, {1, 3, 4}, Epoch.new!(0, :tt), Frame.gcrf())

  test "SANA axes in an inclined eccentric orbit" do
    r = {1, 0, 0}
    n = {0, -0.8, 0.6}
    t = {0, 0.6, 0.8}
    v = V.scale({1, 3, 4}, 1 / :math.sqrt(26))

    for {axes, rows} <- [
          rtn: {r, t, n},
          ric: {r, t, n},
          lvlh: {t, V.scale(n, -1), V.scale(r, -1)},
          vnc: {v, n, V.cross(v, n)},
          tnw: {v, V.cross(n, v), n}
        ] do
      {:ok, local} = LocalOrbitalFrame.prepare(chief(), axes, :inertial)
      for i <- 0..2, do: close(elem(local.matrix, i), elem(rows, i), 1.0e-15)
      {x, y, z} = local.matrix
      close(V.cross(x, y), z, 1.0e-15)
      assert local.omega == {0, 0, 0}
    end
  end

  test "rotating state velocity differentiates relative coordinates with plane-changing acceleration" do
    c = chief()
    a = {-0.008, 0.0003, 0.0005}
    dr = {2, 3, -1}
    dv = {0.01, -0.02, 0.04}
    dt = 0.01

    for axis <- [:rtn, :lvlh, :vnc, :tnw] do
      {:ok, f} = LocalOrbitalFrame.prepare(c, axis, :rotating, a)
      {p, v} = LocalOrbitalFrame.to_local(f, dr, dv)
      {r2, v2} = LocalOrbitalFrame.from_local(f, p, v)
      close(dr, r2, 1.0e-14)
      close(dv, v2, 1.0e-15)

      {:ok, {pos, vel}} =
        LocalOrbitalFrame.relative(f, %{
          c
          | position_km: V.add(c.position_km, dr),
            velocity_km_s: V.add(c.velocity_km_s, dv)
        })

      close(pos, p, 1.0e-14)
      close(vel, v, 1.0e-15)

      [before, after_pos] =
        for t <- [-dt, dt] do
          r = c.position_km |> V.add(V.scale(c.velocity_km_s, t)) |> V.add(V.scale(a, t * t / 2))

          {:ok, axes} =
            LocalOrbitalFrame.prepare(
              %{c | position_km: r, velocity_km_s: V.add(c.velocity_km_s, V.scale(a, t))},
              axis,
              :inertial
            )

          Matrix.rotate(axes.matrix, V.add(dr, V.scale(dv, t)))
        end

      close(v, V.scale(V.subtract(after_pos, before), 1 / (2 * dt)), 1.0e-10)
    end
  end

  test "undefined axes, mismatched deputy and unspecified rotating acceleration" do
    c = chief()
    {:ok, f} = LocalOrbitalFrame.prepare(c, :rtn, :inertial)

    for {r, v} <- [{{0, 0, 0}, {1, 0, 0}}, {{1, 0, 0}, {0, 0, 0}}, {{1, 2, 3}, {2, 4, 6}}] do
      assert {:error, :degenerate_orbit} =
               LocalOrbitalFrame.prepare(%{c | position_km: r, velocity_km_s: v}, :vnc, :inertial)
    end

    assert {:error, :unsupported_reference_frame} =
             LocalOrbitalFrame.prepare(%{c | frame: Frame.itrf()}, :rtn, :inertial)

    assert {:error, :invalid_reference_acceleration} =
             LocalOrbitalFrame.prepare(c, :rtn, :rotating)

    assert {:error, :epoch_mismatch} =
             LocalOrbitalFrame.relative(f, %{c | epoch: Epoch.shift(c.epoch, 1)})

    assert {:error, :frame_mismatch} = LocalOrbitalFrame.relative(f, %{c | frame: Frame.teme()})
  end

  test "ERFA 2.0.1 hd2ae and geometric range and angle rates" do
    deg = 180 / :math.pi()
    origin = {6021, 0, 1870}
    cases = File.read!("../orbital_fixtures/standard_suites/erfa/cases.json") |> JSON.decode!()
    %{"inputs" => [ha, dec, lat], "checks" => [az, el]} = cases["hd2ae"]
    site = Topocentric.prepare(origin, lat * deg, 0)
    ray = {:math.cos(dec) * :math.cos(ha), -:math.cos(dec) * :math.sin(ha), :math.sin(dec)}
    r = V.add(origin, V.scale(ray, 2000))
    v = {-1, 2, 3}
    {:ok, look} = Topocentric.look_angles(site, r, v)
    assert_in_delta look.azimuth_deg, az["expected"] * deg, 1.0e-11
    assert_in_delta look.elevation_deg, el["expected"] * deg, 1.0e-12
    assert_in_delta look.range_km, 2000, 2.0e-12
    {east, north, up} = Topocentric.enu(site, r)
    assert Topocentric.sez(site, r) == {-north, east, up}
    dt = 0.01

    [minus, plus] =
      for t <- [-dt, dt], do: elem(Topocentric.look_angles(site, V.add(r, V.scale(v, t)), v), 1)

    for {pos, rate} <- [
          range_km: :range_rate_km_s,
          azimuth_deg: :azimuth_rate_deg_s,
          elevation_deg: :elevation_rate_deg_s
        ] do
      assert_in_delta (plus[pos] - minus[pos]) / (2 * dt), look[rate], 1.0e-9
    end
  end

  test "exact and round-off vertical rays and coincidence" do
    for {lat, lon} <- [{0, 0}, {35, 72}, {90, 68}] do
      site = Topocentric.prepare({2000, 3000, 5300}, lat, lon)

      for sign <- [-1, 1] do
        r = V.add(site.origin, V.scale(elem(site.basis, 2), 0.1 * sign))
        {:ok, look} = Topocentric.look_angles(site, r, {0, 0, 0})
        assert look.azimuth_deg == nil
        assert look.azimuth_rate_deg_s == nil
        assert look.elevation_rate_deg_s == nil
        assert_in_delta look.elevation_deg, sign * 90, 1.0e-8
        assert look.range_rate_km_s == 0
      end

      assert {:error, :coincident_site} = Topocentric.look_angles(site, site.origin, {0, 0, 0})
    end
  end
end
