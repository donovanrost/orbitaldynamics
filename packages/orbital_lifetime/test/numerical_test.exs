defmodule Orbital.Lifetime.NumericalTest do
  use ExUnit.Case, async: false
  alias Orbital.Lifetime.{Decay, Orbit, Disposal, Reference}
  @moduletag :integration
  @moduletag timeout: 600_000
  @cases [
    {350, 0, 51.6, 0.004},
    {450, 0, 51.6, 0.02},
    {550, 0, 97.6, 0.04},
    {300, 0.02, 51.6, 0.01},
    {250, 0.1, 51.6, 0.01}
  ]

  test "ninety days of J2 and drag with monthly weather and convergence checks" do
    for {p, e, i, b} = fixture <- @cases do
      {^p, da, estimate, hp, predicted} = Reference.compare(fixture)
      assert_in_delta estimate, da, 0.05 * abs(da)
      assert_in_delta predicted, hp, max(1.0, 0.1 * abs(hp))
      c = Reference.context()
      start = Orbit.mean(Reference.state(p, e, i))

      for refined <- [%{c | step: 0.5}, %{c | resolution: 2}] do
        r = Decay.run(refined, start, b)
        refute r.hit
        assert_in_delta start.a - r.state.a, estimate, abs(estimate) * 0.03
      end

      if p == 300 do
        {_, _, _, perturbed, _} = Reference.compare(fixture, Reference.extra())
        assert_in_delta perturbed, hp, 0.25
      end
    end
  end

  test "decay through the terminal regime" do
    c = Reference.context()
    s = Reference.state(300, 0, 51.6)
    r = Decay.run(c, Orbit.mean(s), 0.01)
    assert r.hit
    assert r.flag["elapsed_s"] < r.t
    assert {:reentered, actual} = Reference.terminal(c, s, 0.01)
    assert_in_delta r.t, actual, 0.05 * actual
  end

  test "numerical lifetimes resolve both sides of the disposal threshold" do
    c = Reference.context()
    s = Reference.state(330, 0, 51.6)

    input = %{
      "epoch_s" => c.epoch,
      "orbit" => %{
        "position_km" => Tuple.to_list(s.position_km),
        "velocity_km_s" => Tuple.to_list(s.velocity_km_s)
      },
      "mass_kg" => 220,
      "area_m2" => 1,
      "drag_coefficient" => 2.2,
      "max_years" => 60 / 365.25
    }

    d = Orbital.Lifetime.disposal!(input, weather: %{"nominal" => c.w})
    burns = d["remedies"]["delta_v_m_s"]
    areas = d["remedies"]["effective_area_m2"]

    for {key, offset, pass} <- [{"failing", -1, false}, {"passing", 1, true}] do
      mean = Orbit.mean(s)
      limit = %{c | limit: 60 * 86400}
      assert Decay.run(limit, Disposal.lower(mean, burns[key]), 0.01).hit == pass
      assert Decay.run(limit, mean, areas[key] / 220).hit == pass
      target = Disposal.lower(mean, burns[key] + offset)
      start = Reference.osculating(target)
      assert_in_delta Orbit.perigee(Orbit.mean(start)), Orbit.perigee(target), 0.01
      assert {:reentered, time} = Reference.terminal(c, start, 0.01)
      assert time <= limit.limit == pass
    end
  end
end
