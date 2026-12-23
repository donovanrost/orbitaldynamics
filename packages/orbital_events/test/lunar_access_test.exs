defmodule Orbital.Events.LunarAccessTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{AccessGeometry, Topocentric, FrameTransform}
  alias Orbital.Astro.Environment.LunarOrientation
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Trajectory, SurfaceSite}
  alias Orbital.Events.EventDetectors.AccessWindows
  alias Orbital.Events.Events.Products
  @epoch Epoch.new!(820_500_000)
  defp rows(name) do
    for row <- File.stream!("../orbital_astro/test/fixtures/cislunar/#{name}.csv") do
      for v <- String.split(String.trim(row), ","), do: elem(Float.parse(v), 0)
    end
  end

  test "south polar look angles and crossings agree with SPICE" do
    moon = CentralBody.moon()
    site = SurfaceSite.new!("pole", -85, 30)
    {:ok, l} = LunarOrientation.prepare(:bundled, {@epoch, Epoch.add(@epoch, 14400)})
    c = %FrameTransform.Context{lunar: l}
    source = {Frame.moon_me(), c}
    fixed = Topocentric.prepare(site, moon)

    for [t, x, y, z, az, el] <- rows("site") do
      s = StateVector.new!({x, y, z}, {0, 0, 0}, Epoch.add(@epoch, t), Frame.moon_icrf())
      {:ok, e} = AccessGeometry.elevation(s, AccessGeometry.site(site, moon), source)
      assert_in_delta e, el, 1.0e-6
      {:ok, m} = FrameTransform.prepare(s.frame, Frame.moon_me(), s.epoch, c)

      {:ok, look} =
        Topocentric.look_angles(fixed, FrameTransform.position(m, s.position_km), {0, 0, 0})

      assert_in_delta look.azimuth_deg, az, 1.0e-6
    end

    n = :math.sqrt(moon.mu_km3_s2 / 1900 / 1900 / 1900)

    states =
      for t <- 0..14400//10 do
        x = 1900 * :math.cos(t * n)
        z = 1900 * :math.sin(t * n)
        StateVector.new!({x, 0, z}, {-n * z, 0, n * x}, Epoch.add(@epoch, t), Frame.moon_icrf())
      end

    traj = %Trajectory{scenario_id: "polar", states: states, assumptions: %{}}
    opts = [ground_station: site, central_body: moon, site_orientation: source]

    for detector <- [&AccessWindows.detect/2, &Products.access/2] do
      assert {:ok, [_, _] = events} = detector.(traj, opts)
      edges = Enum.flat_map(events, &[&1.starts_at, &1.ends_at])

      for {e, [t]} <- Enum.zip(edges, rows("crossings")),
          do: assert_in_delta(Epoch.diff(e, @epoch), t, 0.001)
    end

    assert {:error, _} = AccessWindows.detect(traj, Keyword.delete(opts, :site_orientation))
    assert {:error, _} = AccessWindows.detect(traj, Keyword.delete(opts, :central_body))
  end
end
