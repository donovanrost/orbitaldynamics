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

  alias Orbital.MissionAnalysis.Resource.Battery
  alias Battery.{Bus, Circuit}
  alias Orbital.MissionAnalysis.CircuitFixture
  @direct %{"kind" => "battery_bus", "id" => "main"}
  defp direct_config do
    g = %{
      "kind" => "solar_array",
      "shadow_model" => "cylindrical_point_sun",
      "solar_irradiance_w_m2" => 1361,
      "panels" => [@panel],
      "electrical" => %{"cell" => @cell, "channels" => [@direct]}
    }

    CircuitFixture.config()
    |> Map.drop(~w(charge_converter_efficiency discharge_converter_efficiency))
    |> Map.merge(%{"series" => 8, "generation" => g, "shed_order" => ["payload", "aux"]})
  end

  test "direct wiring rejects converters, mixed channels, double counting and energy shortcuts" do
    c = direct_config()
    {:ok, s, a} = Battery.prepare(nil, nil, c)
    assert a["transfer_architecture"] == "unregulated_battery_bus"
    assert Battery.reserve_bound(s, [], [], 0) == :unknown
    assert Battery.phase_bounds(s, [], [], 0, 0) == :unknown
    assert Battery.transfer(s, 0) == :unknown
    assert Battery.extend_transfer(nil, nil, 0, 1, s) == :unknown
    assert SolarArray.fixed_pose_bound(s.generation_session, nil, nil, nil, nil) == :unknown

    for bad <- [
          Map.put(c, "charge_converter_efficiency", 1),
          Map.put(c, "shed_order", ["a", "a"]),
          put_in(c, ["generation", "electrical", "channels"], [@direct, @mppt]),
          put_in(c, ["generation", "electrical", "channels"], [Map.put(@direct, "bus_v", 24)])
        ] do
      assert_raise ArgumentError, fn -> Battery.prepare(nil, nil, bad) end
    end

    for group <- [%{"bad" => 1}, %{"aux" => -1}, %{"aux" => 8, "payload" => 4}] do
      assert_raise ArgumentError, fn -> Bus.loads(c, %{"sheddable_w" => group}, 10) end
    end

    assert_raise ArgumentError, fn ->
      Bus.loads(CircuitFixture.config(), %{"sheddable_w" => %{}}, 1)
    end
  end

  # Independent voltage-grid search. The nested bisections above invert the
  # implicit terminal diode law, without calling the production string solver.
  defp reference_point(z, t, source, load, groups, k) do
    r = if t >= 298, do: 0.1, else: 0.3 - 0.2 * (t - 263) / 35
    x = 3 + z
    high = if t < 273 or z == 1, do: x, else: min(4.0, x + r)
    low = max(3.0, x - r)
    h = fn v -> 8 * v * (4 * amps(source, 8 * v) + (x - v) / r) - load end

    clamp =
      cond do
        high == x -> :blocked
        x + r > 4 -> :cv
        true -> :cc
      end

    cond do
      h.(high) >= 0 ->
        {high, (x - high) / r, clamp, k}

      true ->
        step = (high - low) / 128

        case Enum.find(1..128, fn j -> h.(high - j * step) >= 0 end) do
          nil when groups != [] ->
            reference_point(z, t, source, load - hd(groups), tl(groups), k + 1)

          nil ->
            {low, (x - low) / r, :shortfall, k}

          j ->
            v = bisect(high - j * step, high - (j - 1) * step, h, 52)
            {v, (x - v) / r, :coupled, k}
        end
    end
  end

  @tag timeout: 120_000
  test "coupled current, shunt, taper and ordered shedding agree with independent terminal inversion" do
    cell = Circuit.prepare(direct_config())

    modes =
      for mask <- [[1, 1], [1, 0.18]],
          g <- [0, 5, 1361],
          t <- [263, 273, 298, 320],
          z <- [0.0, 0.05, 0.3, 0.6, 0.95, 1.0],
          {load, groups} <- [{9.0, []}, {65.0, [25.0, 30.0]}] do
        s = %{sample(mask, 301, g) | count: 4}
        p = Bus.point(Bus.prepare(cell, t, [s], load, groups), z, 0.0, 0)
        {v, i, mode, k} = reference_point(z, t, oracle(mask, 301, g), load, groups, 0)
        assert_in_delta p.v, 8 * v, 8 * v * 1.0e-9
        close(p.i, i)
        assert {p.mode, p.latch} == {mode, k}
        mode
      end

    assert Enum.sort(Enum.uniq(modes)) == Enum.sort([:cc, :cv, :coupled, :shortfall, :blocked])
  end

  test "a blocking transition separates two power peaks and four roots" do
    cell = %{Circuit.prepare(direct_config()) | min_v: 0.1, discharge_a: 40.0}
    {e, _} = prepare([%{@string | "cells_per_group" => 4, "mask" => [1], "count" => 20}])
    s = Curve.string(hd(hd(e.channels).strings), 1361)
    power = fn v -> v * ((3.6 - v / 8) / 0.1 + Curve.current([s], v)) end

    assert Enum.map([28.8, 14.4, 10.6, 9.0, 0.8], &(power.(&1) > 250)) == [
             false,
             true,
             false,
             true,
             false
           ]

    # The array is blocked at the highest-voltage root.
    p = Bus.point(Bus.prepare(cell, 298, [s], 250, []), 0.6, 0.0, 0)
    assert_in_delta p.v, (28.8 + :math.sqrt(28.8 * 28.8 - 4 * 0.8 * 250)) / 2, 1.0e-10
    p = Bus.point(Bus.prepare(cell, 298, [s], 270, []), 0.6, 0.0, 0)
    assert p.i > 18
    assert_in_delta power.(p.v), 270, 1.0e-9
  end

  test "highest voltage root, bare-pack tangency, direction split and shortfall maximum" do
    cell = Circuit.prepare(direct_config())
    cell = %{cell | min_v: 0.1, discharge_a: 40.0, ns: 1.0}
    point = fn watts -> Bus.point(Bus.prepare(cell, 298, [], watts, []), 0.6, 0.0, 0) end
    # 3.6 i - 0.1 i² = 26 has roots 10 and 26 A.
    assert_in_delta point.(26).i, 10, 1.0e-10
    assert_in_delta point.(32.4).i, 18, 1.0e-6
    assert_in_delta point.(33).i, 18, 1.0e-10
    assert point.(33).mode == :shortfall
    assert_in_delta point.(0).i, 0, 1.0e-12
    assert catch_throw(Bus.point(Bus.prepare(cell, 298, [], 0, []), 0.6, 4.0, 0)) == :domain
    m = Bus.prepare(Circuit.prepare(direct_config()), 298, [], 2.0, [])
    assert %{mode: :shortfall, i: +0.0, h: -2.0} = Bus.point(m, 0.0, 0.05, 0)
    assert %{mode: :coupled, i: i, v: v} = Bus.point(m, 1.0, -0.09, 0)
    assert i > 0 and v > 32
    assert_in_delta i * v, 2, 1.0e-12
    assert %{mode: :blocked, i: +0.0} = Bus.point(%{m | load: 0.0}, 1.0, -0.09, 0)

    assert %{mode: :coupled, i: charge} =
             Bus.point(
               Bus.prepare(
                 Circuit.prepare(direct_config()),
                 298,
                 [sample([1, 1], 301, 1361)],
                 2.0,
                 []
               ),
               0.0,
               0.05,
               0
             )

    assert charge < 0
  end

  # For this integration check set both solar resistances in series to zero.
  # Then the terminal diode law is explicit and RK4 needs one bisection per stage.
  defp rates({z, v}) do
    i0 = (0.53 - 2.72 / 900) / (:math.exp(2.72 / 0.081) - 1)

    i =
      bisect(
        -1.0,
        1.0,
        fn i ->
          bus = 8 * (3 + z - v - 0.1 * i)
          u = bus / 16
          30 / bus - i - (0.53 - u / 900 - i0 * (:math.exp(u / 0.081) - 1))
        end,
        52
      )

    {-i / 3600, (i - v / 0.05) / 600}
  end

  defp add({z, v}, {dz, dv}, h), do: {z + h * dz, v + h * dv}

  defp integrate(h) do
    Enum.reduce(1..round(300 / h), {0.6, 0.0}, fn _, s ->
      a = rates(s)
      b = rates(add(s, a, h / 2))
      c = rates(add(s, b, h / 2))
      d = rates(add(s, c, h))
      s |> add(a, h / 6) |> add(b, h / 3) |> add(c, h / 3) |> add(d, h / 6)
    end)
  end

  defp replay_bus(c, string, steps, load) do
    {:ok, session, _} = Battery.prepare(nil, nil, c)
    input = %{segment_start_s: 0.0, mode: %{"parameters" => %{"power_load_w" => load}}}

    Enum.reduce(steps, {Battery.initial(session), nil}, fn dt, {state, prior} ->
      {:ok, next, result} =
        Bus.step(state, session, input, dt, [{%{id: "main"}, [string]}], %{}, load, 0)

      if prior, do: assert(result.metrics["bus_start_v"] === prior.metrics["terminal_v"])
      {next, result}
    end)
  end

  test "coupled polarization converges against step-doubled RK4 and joins exactly" do
    {z, v} = integrate(0.125)
    {z2, v2} = integrate(0.25)
    assert_in_delta z, z2, 1.0e-12
    assert_in_delta v, v2, 1.0e-12

    c =
      put_in(direct_config(), ["cell", "rc"], %{
        "capacitance_f" => 600,
        "resistance_ohm" => [0.05, 0.05, 0.05]
      })

    string = %{sample([1, 1], 301, 1361) | r: 0.0, block: 0.0}

    errors =
      for h <- [60, 10, 2, 0.5] do
        steps = List.duplicate(h, round(300 / h))
        {s, _} = replay_bus(c, string, steps, 30)
        {split, _} = replay_bus(c, string, Enum.flat_map(steps, &[&1 / 3, 2 * &1 / 3]), 30)
        {abs(s["soc"] - z), abs(s["polarization_v"] - v), abs(s["soc"] - split["soc"])}
      end

    for [{a, b, d}, {x, y, e}] <- Enum.chunk_every(errors, 2, 1, :discard) do
      assert x < a and y < b and e < d
    end

    {ez, ev, _} = List.last(errors)
    assert ez < 1.0e-7 and ev < 1.0e-7
  end

  test "regulated conversion losses flip the reserve decision for the same pack and field" do
    c = Map.put(direct_config(), "max_depth_of_discharge", 0.45)
    s = sample([1, 1], 301, 1361)
    {direct, dr} = replay_bus(c, s, List.duplicate(10, 36), 28)

    regulated =
      c
      |> Map.drop(["shed_order"])
      |> Map.merge(%{
        "charge_converter_efficiency" => 0.9,
        "discharge_converter_efficiency" => 0.9
      })
      |> put_in(["generation", "electrical", "channels"], [
        %{@det | "conversion_efficiency" => 0.9}
      ])

    {:ok, session, _} = Battery.prepare(nil, nil, regulated)
    net = 28 * Curve.current([s], 28) * 0.9 - 28

    {fixed, fr} =
      Enum.reduce(1..36, {Battery.initial(session), nil}, fn _, {s, _} ->
        {:ok, s, r} = Circuit.step(s, session.circuit, 298, net, 10)
        {s, r}
      end)

    assert_in_delta direct["soc"], 0.5536607997, 1.0e-9
    assert_in_delta fixed["soc"], 0.5418995517, 1.0e-9
    assert hd(dr.checks).status == :supported
    assert hd(fr.checks).status == :violated
  end

  test "CV shunt closes terminal work and blocked charge spills all usable array power" do
    c = Map.put(direct_config(), "initial_soc", 0.95)
    s = %{sample([1, 1], 301, 1361) | count: 4}
    {state, result} = replay_bus(c, s, [360], 0)
    assert result.metrics["bus_mode"] == "cv"
    assert result.metrics["terminal_v"] == 32
    assert_in_delta state["soc"], 1 - 0.05 / :math.exp(1), 1.0e-12
    input_wh = 32 * Curve.current([s], 32) / 10
    assert_in_delta state["curtailed_wh"], input_wh - 32 * (state["soc"] - 0.95), 1.0e-10
    assert_in_delta result.metrics["shunted_w"], state["curtailed_wh"] * 10, 1.0e-10
    {blocked, r} = replay_bus(Map.put(c, "temperature_k", 263), s, [360], 10)
    assert r.metrics["bus_mode"] == "blocked"
    assert blocked["soc"] == 0.95
    assert_in_delta r.metrics["shunted_w"], r.metrics["generation_w"] - 10, 1.0e-10
  end

  test "a discharge crossing sheds only the needed group and stays latched when light returns" do
    c = direct_config()
    {:ok, session, _} = Battery.prepare(nil, nil, c)

    input = %{
      mode: %{
        "parameters" => %{"power_load_w" => 27.5, "sheddable_w" => %{"payload" => 8, "aux" => 4}}
      },
      segment_start_s: 0.0
    }

    step = fn state, feed, g, dt ->
      channels = [{%{id: "main"}, [sample([1, 1], 301, g)]}]
      Bus.step(state, session, feed, dt, channels, %{}, 27.5, 0)
    end

    {:ok, next, r} = step.(Battery.initial(session), input, 0, 360)
    assert r.metrics["shed_groups"] == ["payload"]
    assert next["shed_wh"] > 0 and next["shed_wh"] < 0.8
    assert next["unserved_wh"] == 0
    {:ok, lit, r} = step.(next, input, 1361, 60)
    assert r.metrics["shed_groups"] == ["payload"]
    assert_in_delta lit["shed_wh"] - next["shed_wh"], 8 / 60, 1.0e-12
    {:ok, reset, r} = step.(lit, %{input | segment_start_s: 420.0}, 1361, 60)
    assert r.metrics["shed_groups"] == []
    assert reset["shed_wh"] == lit["shed_wh"]
    {short, r} = replay_bus(c, sample([1, 1], 301, 0), [10], 100)
    assert short["unserved_wh"] > 0
    assert short["shed_wh"] == 0
    assert r.metrics["bus_mode"] == "shortfall"
  end

  # Reference each cell separately at a shared current, then bypass the
  # series sum. The negative bracket exceeds seven open-circuit voltages.
  defp resolved(groups) do
    i0 = (0.53 - 2.72 / 900) / (:math.exp(2.72 / 0.081) - 1)

    fn i ->
      Enum.reduce(groups, -0.35 - 0.08 * i, fn cells, v ->
        section =
          if 0.0 in cells do
            -0.5
          else
            Enum.sum_by(cells, fn f ->
              bisect(
                -32,
                4,
                fn x ->
                  u = x + i * 0.08
                  f * (0.53 - u / 900) - i - i0 * (:math.exp(u / 0.081) - 1)
                end,
                55
              )
            end)
          end

        v + max(-0.5, section)
      end)
    end
  end

  test "per-cell series inversion lies between geometric reductions at DET and global tracking" do
    for factors <- [[0.0], [0.08], [0.45, 0.82], [0.16, 0.25, 0.51, 0.74], [0.9, 0.9]] do
      cells = factors ++ List.duplicate(1.0, 8 - length(factors))
      reference = resolved([cells, List.duplicate(1.0, 8)])

      for ch <- [@det, @mppt] do
        [low, high] =
          for fraction <- [Enum.min(cells), Enum.sum(cells) / 8] do
            {e, _} = prepare([%{@string | "mask" => [fraction, 1]}], [ch])
            {w, _} = Electrical.evaluate(e, @sun, 1361, %{})
            w
          end

        exact =
          if ch == @det,
            do: 28 * amps(reference, 28),
            else: refine_peak(fn i -> i * reference.(i) end, 0, amps(reference, 0), 2048)

        assert low <= exact + 1.0e-9 and exact <= high + 1.0e-9

        if System.get_env("SOLAR_RAY_REFERENCE"),
          do: IO.inspect({factors, ch["kind"], low, exact, high})
      end
    end
  end
end
