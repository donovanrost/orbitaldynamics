defmodule Orbital.Deployment.OrbitTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Constellation.ShellOrbit
  alias Orbital.Deployment.Orbit
  alias Orbital.Foundation.Epoch

  test "secular increments match calibrated finite differences at fixed mean inclination" do
    for h <- [400, 500, 600], i <- [53, :sso] do
      orbit = ShellOrbit.calibrate!(h, i, Orbit.year())
      m = Orbit.model(orbit, true)

      for d <- [-50, -10, -1, 1, 10, 50] do
        target = Orbit.model(ShellOrbit.calibrate!(h + d, m.i, Orbit.year()), true)
        {u, w} = Orbit.rates(m, m.a + d)
        assert_in_delta (360 / u - 360 / m.u) / (360 / target.u - 360 / m.u), 1, 0.005
        assert_in_delta (w - m.w) / (target.w - m.w), 1, 0.005
      end
    end
  end

  test "ascending node fit recovers release phase and node across the origin" do
    orbit = ShellOrbit.calibrate!(500, 53, Orbit.year())
    m = Orbit.model(orbit, true)

    for phase <- [0, 0.1, 179, 359.9] do
      s = Orbit.release(m, m.a, phase, 359, Epoch.new!(0, :utc), orbit)
      mean = Orbit.separate(m, s, 0.0, [0, 0, 0], 0.0)
      assert_in_delta mean.a, m.a, 0.001
      assert_in_delta Orbit.wrap(mean.u - phase), 0, 0.001
      assert_in_delta mean.w, 359, 0.001
    end
  end
end
