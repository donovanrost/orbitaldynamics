defmodule Orbital.Lifetime.ReentryNumericalTest do
  use ExUnit.Case, async: false
  alias Orbital.Lifetime
  alias Orbital.Lifetime.{Orbit, Decay, Reference, Reentry.Flight, Reentry.Terminal}
  alias Orbital.Astro.{EarthOrientation.Timeline, ReferenceData.MsisWeather}
  alias Orbital.Foundation.{Ellipsoid, Epoch, Vector3}
  @moduletag :integration
  @moduletag timeout: 600_000
  @t 852_033_600
  @b 0.022

  defp context do
    w = MsisWeather.band!("moderate")
    eop = Terminal.orientation(Timeline.nominal(), @t, @t + 100 * 86400)

    Decay.prepare(
      %{
        epoch: @t,
        limit: 100 * 86400,
        floor: 120,
        backend: Reference.backend(),
        weather: w,
        w: w,
        eop: eop,
        frame: {:iers, eop},
        interface: 80,
        handoff: 1.0,
        resolution: 1,
        step: 1
      },
      w
    )
  end

  defp initial(p, q, i) do
    Flight.initial(
      %{
        "perigee_km" => p,
        "apogee_km" => q,
        "inclination_deg" => i,
        "raan_deg" => 23,
        "argument_of_perigee_deg" => 40,
        "mean_argument_of_latitude_deg" => 40
      },
      @t
    )
  end

  defp row(state) do
    {Epoch.to_seconds(state.epoch),
     %{
       "position_km" => Tuple.to_list(state.position_km),
       "velocity_km_s" => Tuple.to_list(state.velocity_km_s)
     }}
  end

  defp unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))

  defp separation(hybrid, direct) do
    r = unit(direct.position_km)
    n = unit(Vector3.cross(r, direct.velocity_km_s))
    t = Vector3.cross(n, r)
    delta = Vector3.subtract(hybrid.position_km, direct.position_km)
    along = Vector3.dot(delta, t)

    {Vector3.dot(delta, r), along, Vector3.dot(delta, n),
     along / Vector3.dot(direct.velocity_km_s, t)}
  end

  defp surface(point), do: Ellipsoid.normal(point["latitude_deg"], point["longitude_deg"])

  test "handoff closure, one-revolution losses, threshold shifts and full numerical epochs" do
    c = context()

    for {p, q, i} <- [{220, 220, 51.6}, {320, 320, 97.6}, {210, 480, 51.6}, {345, 345, 51.6}] do
      a = {s, state, _} = initial(p, q, i)
      avg = Decay.run(c, s, @b, false)
      {start, err} = Orbit.osculating(avg.state, Epoch.new!(@t + avg.t, :utc))
      assert err["a"] <= 0.001
      assert max(err["x"], err["y"]) <= 1.0e-7
      assert Enum.all?(~w(node i u), &(err[&1] <= 1.0e-6))
      period = Orbit.period(avg.state.a)
      actual = Orbit.mean(start).a - Orbit.mean(Reference.fly(c, start, @b, period)).a
      short = Decay.prepare(%{c | epoch: @t + avg.t, limit: period, handoff: 1.0e8}, c.w)
      estimated = avg.state.a - Decay.run(short, avg.state, @b, false).state.a

      [{early, _}, {nom, point}, {late, _}] =
        for h <- [0.5, 1, 2] do
          {r, _} = Flight.run(%{c | handoff: h}, a, @b)
          {r["remaining_s"], r["point"]}
        end

      {direct, _} = Terminal.fly(c, state, @b, c.limit)
      full = Epoch.to_seconds(direct.epoch) - @t

      delta = separation(start, Reference.fly(c, state, @b, avg.t))

      distance =
        if p == 220 do
          other = Terminal.point(c.eop, @t + full, direct.position_km)
          6371 * :math.acos(min(1, Vector3.dot(surface(point), surface(other))))
        end

      if System.get_env("REENTRY_METRICS"),
        do: IO.inspect({p, q, actual, estimated, early, nom, late, full, delta, distance})

      # Fixture-specific limits on absolute RTN projections in km and
      # transverse time in seconds. Long arcs lose phase fidelity.
      limits =
        case {p, q} do
          {220, 220} -> [0.1, 4, 0.5, 0.5]
          {320, 320} -> [1, 70, 0.5, 9]
          {210, 480} -> [3, 250, 8, 32]
          {345, 345} -> [220, 1900, 25, 245]
        end

      for {value, limit} <- Enum.zip(Tuple.to_list(delta), limits), do: assert(abs(value) < limit)
      if p == 220, do: assert(distance < 1150)
      assert_in_delta estimated, actual, 0.03 * actual
      assert_in_delta nom, full, max(300, 0.005 * full)
      assert_in_delta early, nom, 600
      assert_in_delta late, nom, 600
    end
  end

  test "interface point agrees with a separately sampled small-step arc" do
    c = context()
    a = {_, state, _} = initial(150, 150, 51.6)
    {r, hit} = Flight.run(c, a, @b)
    other = Reference.fly(Map.put(c, :max_step, 10), state, @b, r["remaining_s"])
    assert Vector3.norm(Vector3.subtract(hit.position_km, other.position_km)) < 0.01
    {lat, lon, height} = Terminal.geodetic(c.eop, r["reentry_epoch_s"], other.position_km)
    assert_in_delta height, 80, 0.002
    assert_in_delta lat, r["point"]["latitude_deg"], 0.0001
    assert_in_delta lon, r["point"]["longitude_deg"], 0.0001
  end

  test "numerical history recovers effective drag" do
    c = context()
    {_, state, _} = initial(300, 300, 51.6)
    history = [row(state) | for(k <- 1..4, do: row(Reference.fly(c, state, @b, k * 86400)))]
    f = fn -> Lifetime.fit_drag!(history, weather: %{"nominal" => c.w}) end
    fit = f.()

    if System.get_env("REENTRY_METRICS"),
      do: IO.inspect({fit, Enum.sort(for _ <- 1..3, do: elem(:timer.tc(f), 0))})

    refute fit["at_bound"]
    assert_in_delta fit["effective_cd_area_mass_m2_kg"], @b, 0.01 * @b
    assert_raise ArgumentError, fn -> Lifetime.fit_drag!(history, noise_km: 100) end

    assert_raise ArgumentError, fn ->
      Lifetime.fit_drag!(List.insert_at(history, 1, hd(history)), weather: %{"nominal" => c.w})
    end
  end

  test "drag and residual time windows shrink along the same trajectory" do
    c = context()
    {_, state, _} = initial(160, 160, 51.6)

    for source <- ["drag_log_sigma", "time_log_sigma"] do
      widths =
        for x <- [state, Reference.fly(c, state, @b, 9000), Reference.fly(c, state, @b, 15000)] do
          {t, o} = row(x)

          r =
            Lifetime.reentry!(
              %{
                "epoch_s" => t,
                "orbit" => o,
                "area_m2" => 1,
                "mass_kg" => 100,
                "drag_coefficient" => 2.2,
                "uncertainty" => %{source => 0.1, "samples" => 200}
              },
              weather: %{"nominal" => c.w},
              eop: c.eop
            )

          h = r["heuristic"]

          assert_in_delta h["upper_epoch_s"] - h["lower_epoch_s"],
                          0.4 * r["nominal"]["remaining_s"],
                          1.0e-6

          if source == "time_log_sigma",
            do: assert(Enum.all?(r["sampled"]["draws"], &(&1["point"] == r["nominal"]["point"])))

          p = r["sampled"]["percentiles"]
          [a, b] = p["p05"]["interval_95_epoch_s"]
          [d, e] = p["p95"]["interval_95_epoch_s"]
          {d - b, p["p95"]["epoch_s"] - p["p05"]["epoch_s"], e - a}
        end

      if System.get_env("REENTRY_METRICS"), do: IO.inspect({source, widths})
      assert [{lo1, x, _}, {lo2, y, hi2}, {_, z, hi3}] = widths
      assert x > y and y > z
      assert lo1 > hi2 and lo2 > hi3
    end
  end
end
