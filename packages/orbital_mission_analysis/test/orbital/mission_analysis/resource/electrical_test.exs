defmodule Orbital.MissionAnalysis.Resource.ElectricalTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias SolarArray.Electrical
  alias Electrical.Curve

  @cell %{
    "reference_k" => 301,
    "reference_w_m2" => 1361,
    "min_k" => 190,
    "max_k" => 405,
    "max_w_m2" => 1700,
    "il_a" => 0.53,
    "voc_v" => 2.72,
    "a_v" => 0.081,
    "series_ohm" => 0.08,
    "shunt_ohm" => 900,
    "alpha_il_a_k" => 0.00032,
    "beta_voc_v_k" => -0.006,
    "iam_b" => 0.035
  }
  @mppt %{
    "kind" => "mppt",
    "id" => "main",
    "min_v" => 0,
    "max_v" => 80,
    "tracking_efficiency" => 1,
    "conversion_efficiency" => 1
  }
  @det %{"kind" => "det_bus", "id" => "main", "bus_v" => 28, "conversion_efficiency" => 1}
  @string %{
    "channel" => "main",
    "count" => 1,
    "cells_per_group" => 8,
    "mask" => [1, 1],
    "harness_ohm" => 0.08,
    "blocking_v" => 0.35,
    "bypass_v" => 0.5,
    "temperature_k" => 301
  }
  @panel %{"id" => "wing", "area_m2" => 1, "normal_body" => [1, 0, 0], "strings" => [@string]}
  @sun [%{"incidence_cosine" => 1.0}]

  defp prepare(strings, channels \\ [@mppt], opts \\ %{}) do
    Electrical.prepare(Map.merge(%{"channels" => channels, "cell" => @cell}, opts), [
      %{@panel | "strings" => strings}
    ])
  end

  defp sample(mask, t, g) do
    {e, _} = prepare([%{@string | "mask" => mask, "temperature_k" => t}])
    Curve.string(hd(hd(e.channels).strings), g)
  end

  # Independent terminal formulation. At fixed current bisect each group's
  # terminal voltage between the bypass drop and a generous open-circuit bound.
  defp bisect(a, b, _, 0), do: (a + b) / 2

  defp bisect(a, b, f, n) do
    x = (a + b) / 2
    if f.(x) > 0, do: bisect(x, b, f, n - 1), else: bisect(a, x, f, n - 1)
  end

  defp oracle(mask, t, g) do
    a = 0.081 * (t / 301)
    il = 0.53 + 0.00032 * (t - 301)
    voc = 2.72 - 0.006 * (t - 301)
    i0 = (il - voc / 900) / (:math.exp(voc / a) - 1)
    ratios = Enum.map(mask, &(&1 * g / 1361))

    fn i ->
      Enum.reduce(ratios, -0.35 - 0.08 * i, fn r, v ->
        if r == 0 do
          v - 0.5
        else
          v +
            bisect(
              -0.5,
              40,
              fn terminal ->
                u = terminal / 8 + i * 0.08
                r * (il - u / 900) - i - i0 * (:math.exp(u / a) - 1)
              end,
              55
            )
        end
      end)
    end
  end

  defp amps(f, v), do: bisect(0, 1, fn i -> f.(i) - v end, 60)

  defp close(actual, expected),
    do: assert_in_delta(actual, expected, 1.0e-9 * max(1, abs(expected)))

  test "implicit terminal equation, open-circuit cutoff, DET and bypass knees" do
    for mask <- [[1, 1], [1, 0.18], [1, 0], [0, 0], [0.25, 1, 0.8]],
        t <- [190, 301, 405],
        g <- [0, 0.01, 700, 1361, 1700] do
      s = sample(mask, t, g)
      f = oracle(mask, t, g)

      for v <- [0, 0.00001, 15, 28, max(0.0, f.(0) - 1.0e-6), max(0.0, f.(0) + 1.0e-6), 80] do
        close(Curve.current([s], v), amps(f, v))
      end

      for ratio <- [0.01, 0.5, 0.99], i = ratio * amps(f, 0), i > 1.0e-12 do
        close(elem(Curve.voltage(s, i), 0), f.(i))
      end
    end

    s = sample([1, 0.2], 301, 1361)
    assert Curve.current([s], 14) > 0.5
    assert Curve.current([s], 27) < 0.11
    assert Curve.current([s], 27) > 0.09
  end

  # Search current, independently of the production voltage regimes. Refine
  # the best dense sample and explicitly include both constrained endpoints.
  defp sweep(f, low, high) do
    a = amps(f, high)
    b = amps(f, low)
    p = fn i -> i * f.(i) end
    max(refine_peak(p, a, b, 100_000), max(a * high, b * low))
  end

  defp refine_peak(p, a, b, steps) do
    h = (b - a) / steps
    k = Enum.max_by(0..steps, fn k -> p.(a + h * k) end)

    {x, y} =
      Enum.reduce(1..48, {max(a, a + h * (k - 1)), min(b, a + h * (k + 1))}, fn _, {l, r} ->
        u = (2 * l + r) / 3
        v = (l + 2 * r) / 3
        if p.(u) > p.(v), do: {l, v}, else: {u, r}
      end)

    max(p.((x + y) / 2), max(p.(a), p.(b)))
  end

  @tag timeout: 120_000
  test "global tracking against dense independent sweeps with partial masks and windows" do
    :rand.seed(:exsss, {42, 98, 62})

    random =
      for _ <- 1..4,
          do:
            {[1, :rand.uniform()], 215 + 175 * :rand.uniform(), 300 + 1200 * :rand.uniform(), 0,
             70}

    for {mask, t, g, low, high} <- [
          {[1, 1], 301, 1361, 0, 80},
          {[1, 0.73, 0.24], 340, 1210, 0, 80},
          {[1, 0.44], 301, 1361, 21, 43},
          {[1, 0.6], 301, 1361, 10, 23},
          {[1, 0], 353, 1000, 0, 40},
          {[1, 1], 280, 1361, 15, 20} | random
        ] do
      {v, i} = Curve.mpp([sample(mask, t, g)], low, high)
      assert v >= low and v <= high
      close(v * i, sweep(oracle(mask, t, g), low, high))
    end
  end

  @tag timeout: 120_000
  test "parallel MPPT matches an independent voltage sweep across all branches" do
    :rand.seed(:exsss, {89, 72, 133})

    for {n, low, high} <- [{2, 0, 60}, {3, 0, 60}, {3, 23, 36}] do
      branches =
        for count <- 1..n do
          mask = [1, :rand.uniform()]
          t = 200 + 190 * :rand.uniform()
          flux = 500 + 1000 * :rand.uniform()
          {%{sample(mask, t, flux) | count: count}, oracle(mask, t, flux)}
        end

      power = fn v ->
        v * Enum.sum_by(branches, fn {s, f} -> s.count * amps(f, v) end)
      end

      {v, i} = Curve.mpp(Enum.map(branches, &elem(&1, 0)), low, high)
      assert v >= low and v <= high
      close(v * i, refine_peak(power, low, high, 2500))
    end
  end

  test "parallel branches share a voltage, with independent blocking and multiplicity" do
    a = sample([1, 0.3], 301, 1361)
    b = %{sample([0, 0.8], 340, 1361) | count: 3}
    f = oracle([1, 0.3], 301, 1361)
    h = oracle([0, 0.8], 340, 1361)

    for v <- [0, 12, 16, 19, 25, 34, 42] do
      close(Curve.current([a, b], v), amps(f, v) + 3 * amps(h, v))
    end

    {v, i} = Curve.mpp([a, b], 0, 50)
    close(i, amps(f, v) + 3 * amps(h, v))
    {x, y} = Curve.mpp([a], 0, 50)
    assert v * i > x * y

    for x <- [v - 0.001, v + 0.001, 12, 16, 18, 25, 35, 40],
        do: assert(x * (amps(f, x) + 3 * amps(h, x)) <= v * i + 1.0e-9)

    assert Curve.current([b], 28) == 0
  end

  test "temperature and irradiance slopes, low light and degradation" do
    for t <- [190, 301, 405] do
      s = sample([1, 1], t, 1361)
      close(elem(Curve.voltage(s, 0), 0), 16 * (2.72 - 0.006 * (t - 301)) - 0.35)
      close(elem(hd(s.groups), 1), 0.53 + 0.00032 * (t - 301))
    end

    points = fn t, g ->
      s = sample([1, 1], t, g)
      {v, i} = Curve.mpp([s], 0, 80)
      {Curve.current([s], 0), v, v * i}
    end

    {i, v, p} = points.(301, 1361)
    {j, w, q} = points.(353, 1361)
    {k, x, r} = points.(301, 680.5)
    assert j > i and w < v and q < p
    assert k < i and x < v and r < p

    {_, f} =
      prepare([@string], [@mppt], %{
        "transmission" => 0.97,
        "radiation" => %{
          "fluence_1mev_e_cm2" => 1.0e15,
          "il_remaining" => 0.95,
          "voc_remaining" => 0.93
        }
      })

    assert Enum.all?(Map.values(f), &(&1 > 0.75 and &1 < 1))
  end

  test "full evidence separates shared-voltage mismatch from operating-point loss" do
    {array, _} = prepare([@string, %{@string | "mask" => [0, 1]}], [@det])
    {bus, %{"channels" => [row]}} = Electrical.evaluate(array, @sun, 1361, %{}, true)

    peaks =
      for mask <- [[1, 1], [0, 1]] do
        {v, i} = Curve.mpp([sample(mask, 301, 1361)], 0, 80)
        v * i
      end

    assert row["parallel_mismatch_w"] > 0
    assert row["operating_point_loss_w"] > 0
    close(bus + row["parallel_mismatch_w"] + row["operating_point_loss_w"], Enum.sum(peaks))
    {^bus, %{"channels" => [compact]}} = Electrical.evaluate(array, @sun, 1361, %{})
    refute Map.has_key?(compact, "parallel_mismatch_w")
  end

  test "channel loss accounting closes, including input and output limits" do
    det =
      Map.merge(@det, %{
        "max_current_a" => 0.4,
        "conversion_efficiency" => 0.9,
        "max_output_w" => 8
      })

    mppt =
      Map.merge(@mppt, %{
        "id" => "second",
        "tracking_efficiency" => 0.96,
        "max_input_w" => 10,
        "conversion_efficiency" => 0.8
      })

    {e, _} = prepare([@string, %{@string | "channel" => "second"}], [det, mppt])
    {watts, %{"channels" => [d, m]}} = Electrical.evaluate(e, @sun, 1361, %{})
    close(watts, 16)
    close(d["input_clipped_w"], d["available_w"] - 11.2)
    close(d["output_clipped_w"], 2.08)
    close(m["tracking_loss_w"], 0.04 * m["available_w"])
    close(m["input_clipped_w"], 0.96 * m["available_w"] - 10)

    for row <- [d, m] do
      close(
        row["available_w"],
        Enum.sum_by(
          ~w(tracking_loss_w input_clipped_w conversion_loss_w output_clipped_w bus_w),
          &row[&1]
        )
      )
    end
  end

  test "angular cutoff and thermal inputs fail closed outside the specified envelope" do
    link = Map.put(Map.delete(@string, "temperature_k"), "temperature_node", "front")
    {e, _} = prepare([link], [@det])

    assert catch_throw(Electrical.evaluate(e, @sun, 1361, %{})) == :solar_temperature_missing

    for t <- [189, 406] do
      assert catch_throw(Electrical.evaluate(e, @sun, 1361, %{"front" => t})) ==
               :solar_operating_envelope
    end

    assert catch_throw(Electrical.evaluate(e, @sun, 1701, %{"front" => 301})) ==
             :solar_operating_envelope

    for x <- [-1, 0, 0.03, 0.5, 1.0] do
      {w, _} = Electrical.evaluate(e, [%{"incidence_cosine" => x}], 1361, %{"front" => 301})
      g = 1361 * max(0, 1.035 * x - 0.035)
      close(w, 28 * amps(oracle([1, 1], 301, g), 28))
    end
  end

  test "fixed-pose channel floors enclose replay throughout a Sun chord" do
    :rand.seed(:exsss, {71, 9, 54})

    for channel <- [
          @mppt,
          %{@mppt | "min_v" => 25, "max_v" => 30},
          Map.put(@mppt, "max_input_w", 5),
          Map.put(@mppt, "max_output_w", 4),
          @det,
          Map.put(@det, "max_current_a", 0.2),
          %{@det | "bus_v" => 48}
        ],
        mask <- [[1, 1], [1, 0.2], [0, 1, 0.6]] do
      c = %{
        "kind" => "solar_array",
        "solar_irradiance_w_m2" => 1361,
        "shadow_model" => "cylindrical_point_sun",
        "electrical" => %{"cell" => @cell, "channels" => [channel]},
        "panels" => [%{@panel | "strings" => [%{@string | "mask" => mask}]}]
      }

      {:ok, solar, _} = SolarArray.prepare(nil, nil, c)
      solar = %{solar | range_bounds: {999.0, 1001.0}}
      assert {:ok, peak} = SolarArray.electrical_peak(solar, 1)
      assert :unknown == SolarArray.electrical_peak(%{solar | irradiance: 1701}, 1)

      for _ <- 1..40 do
        theta = 4 * :rand.uniform() - 2
        q = [:math.cos(theta / 2), 0, 0, :math.sin(theta / 2)]

        bound =
          SolarArray.fixed_pose_bound(solar, q, {1000.0, -10.0, 0.0}, {1000.0, 10.0, 0.0}, 1)

        y = 20 * :rand.uniform() - 10
        phi = :math.atan2(y, 1000.0)
        cos = :math.cos(theta - phi)

        {watts, _} =
          Electrical.evaluate(solar.electrical, [%{"incidence_cosine" => cos}], 1361, %{})

        assert hd(bound["panels"])["minimum_cosine"] <= max(0, cos)
        assert [%{"minimum_bus_w" => floor}] = bound["channels"]
        assert floor == bound["minimum_lit_generation_w"] and floor <= watts and watts <= peak
        if cos > 0.9 and channel["bus_v"] != 48, do: assert(floor > 0)
      end
    end

    cell = %{@cell | "alpha_il_a_k" => 0, "beta_voc_v_k" => 0, "shunt_ohm" => 5.14}
    {e, _} = prepare([@string], [@det], %{"cell" => cell})
    assert e.bound_peak == :unknown
  end

  test "reject mixed rated and electrical configurations and invalid topologies" do
    c = %{
      "kind" => "solar_array",
      "panels" => [@panel],
      "electrical" => %{"channels" => [@mppt], "cell" => @cell},
      "shadow_model" => "cylindrical_point_sun",
      "solar_irradiance_w_m2" => 1361
    }

    assert {:ok, solar, _} = SolarArray.prepare(nil, nil, c)
    alias Orbital.MissionAnalysis.Resource.Battery

    solar = Map.put(solar, :drives, %{"wing" => %{}})

    session = %Battery.Session{
      generation_module: SolarArray,
      generation_session: solar,
      configuration: %{},
      storage: :energy
    }

    assert :unknown == SolarArray.fixed_pose_bound(solar, nil, nil, nil, nil)

    assert_raise ArgumentError, ~r/rated panels/, fn ->
      SolarArray.terminal_power(solar, nil, nil)
    end

    assert :unknown == Battery.reserve_bound(session, [], [], 0)
    assert :unknown == Battery.phase_bounds(session, [], [], 0, 0)
    assert :unknown == Battery.transfer(session, 0)
    assert :unknown == Battery.extend_transfer(nil, nil, 0, 1, session)

    for bad <- [
          Map.put(c, "bus_efficiency", 1),
          Map.put(c, "max_array_input_w", 20),
          put_in(c, ["panels", Access.at(0), "efficiency"], 0.3),
          put_in(c, ["panels", Access.at(0), "rating"], %{}),
          put_in(c, ["electrical", "channels"], [@mppt, @mppt]),
          put_in(c, ["electrical", "cell", "shunt_ohm"], 1),
          put_in(c, ["panels", Access.at(0), "strings"], List.duplicate(@string, 17))
        ] do
      assert_raise ArgumentError, fn -> SolarArray.prepare(nil, nil, bad) end
    end
  end
end
