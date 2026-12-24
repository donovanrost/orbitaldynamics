defmodule Orbital.Attitude.ArticulationTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{Articulation, Law, Profile}
  alias Orbital.Attitude.Articulation, as: A
  alias Orbital.Foundation.{Epoch, Frame, Quaternion, StateVector, Arguments}
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  defp joint(axis, l, h, p \\ 0),
    do: %{
      "axis_body" => axis,
      "min_deg" => l,
      "max_deg" => h,
      "initial_deg" => p,
      "park_deg" => p,
      "max_rate_deg_s" => 10,
      "max_accel_deg_s2" => 2
    }

  defp drive(js), do: Articulation.new!([4, 0, 3], %{"joints" => js})
  defp unit(v), do: Arguments.unit!(v, "ray")
  # Independent azimuth/elevation parameterization, exhaustive azimuth
  # sampling and local golden search. Inner optimum is searched separately.
  defp score({x, y, z}, a, b) do
    h = 0.8 * :math.cos(b * @rad) + 0.6 * :math.sin(b * @rad)

    h * (x * :math.cos(a * @rad) + y * :math.sin(a * @rad)) +
      z * (0.6 * :math.cos(b * @rad) - 0.8 * :math.sin(b * @rad))
  end

  defp maximize(f, l, h) do
    n = ceil((h - l) / 15)
    d = (h - l) / n
    i = Enum.max_by(0..n, fn i -> f.(l + i * d) end)

    {a, b} =
      Enum.reduce(1..60, {max(l, l + (i - 1) * d), min(h, l + (i + 1) * d)}, fn _, {a, b} ->
        x = a + 0.3819660112501051 * (b - a)
        y = b - 0.3819660112501051 * (b - a)
        if f.(x) >= f.(y), do: {a, y}, else: {x, b}
      end)

    Enum.max([f.(l), f.(h), f.((a + b) / 2)])
  end

  test "independent incidence search across laws and stops" do
    frame = Frame.earth_inertial_j2000()
    ray = unit({-3, 4, -2})

    source = fn ts ->
      {:ok,
       for(
         t <- ts,
         do:
           (
             state = StateVector.new!({7000, 7 * t, 0}, {0, 7, 0}, Epoch.new!(t, :utc), frame)

             %{
               state: state,
               environment: %{sun_direction: ray},
               targets: %{"site" => %{state | position_km: {200, 6000, 400}}}
             }
           )
       )}
    end

    z = {:inertial, {0, 0, 1}}

    for law <- [
          Law.inertial({1, 0, 0, 0}),
          Law.nadir(),
          Law.sun_track(z),
          Law.target_track({:body, "site"}, z)
        ] do
      p = Profile.new!(frame, :utc, [Profile.law(0, 200, law, :orbit, 0.1)])
      assert {:ok, pose} = Profile.evaluate(p, %{orbit: source}, 100)
      s = Quaternion.rotate(Quaternion.inverse(pose.quaternion), ray)

      assert_in_delta score(s, 0, 0),
                      V.dot(ray, Quaternion.rotate(pose.quaternion, {0.8, 0, 0.6})),
                      1.0e-12

      for {l, h} <- [{-50, 35}, {-400, 400}], two <- [true, false] do
        js = [joint([0, 0, 1], l, h)] ++ if(two, do: [joint([0, 1, 0], l, h)], else: [])
        d = drive(js)
        {:ok, rows} = A.from_profile(d, p, %{orbit: source}, [{0, 200, ray, nil}])
        {:ok, mid} = A.evaluate(rows, 100)
        achieved = V.dot(A.normal(d, Enum.map(mid, &elem(&1, 0))), s)

        best =
          maximize(
            fn a -> if two, do: maximize(&score(s, a, &1), l, h), else: score(s, a, 0) end,
            l,
            h
          )

        assert_in_delta achieved, best, if(l == -400, do: 1.0e-12, else: 1.0e-10)
      end
    end
  end

  test "analytic rates on free and constrained branches" do
    for js <- [
          [joint([0, 0, 1], -400, 400)],
          [joint([0, 0, 1], -400, 400), joint([0, 1, 0], -400, 400)],
          [joint([0, 0, 1], -10, 10), joint([0, 1, 0], -120, 120)]
        ] do
      d = drive(js)
      s = unit({1, 2, 3})
      ds = V.cross({0.1, -0.2, 0.3}, s)
      solve = fn t -> elem(A.solve(d, unit(V.add(s, V.scale(ds, t))), A.initial(d)), 0) end
      rates = elem(A.solve(d, s, A.initial(d), ds), 1)
      diff = fn h -> Enum.zip_with(solve.(h), solve.(-h), &((&1 - &2) / (2 * h))) end

      for {r, a, b} <- Enum.zip([rates, diff.(0.001), diff.(0.0005)]),
          do: assert_in_delta(r, (4 * b - a) / 3, 1.0e-8)

      {_, dn} = A.forward(d, Enum.zip(solve.(0), rates))
      num = V.scale(V.subtract(A.normal(d, solve.(1.0e-5)), A.normal(d, solve.(-1.0e-5))), 50000)
      assert V.norm(V.subtract(dn, num)) < 1.0e-8
    end
  end

  test "singular hold, alternate branch and nearest winding" do
    d = drive([joint([0, 0, 1], -400, 400, 355)])
    assert {[360.0], _, _, false, false} = A.solve(d, {1, 0, 0}, A.initial(d))
    assert %{singular: true, final: [{356.0, +0.0}]} = A.advance(d, [{355.0, 2.0}], {0, 0, 1}, 10)
    d = drive([joint([0, 0, 1], -10, 10), joint([0, 1, 0], -180, 180)])
    assert {[+0.0, _], _, _, false, false} = A.solve(d, {-1, 0, 0}, A.initial(d))
    assert {[+0.0, _], _, _, false, true} = A.solve(d, {0, 0, 1}, A.initial(d))

    assert_raise ArgumentError, fn ->
      drive([joint([0, 0, 1], -20, 20), joint([0, 0, 1], -20, 20)])
    end
  end

  test "drive execution resists midpoint chatter without changing the optimal solve" do
    for sign <- [-1, 1] do
      assert_raise ArgumentError, ~r/parallel/, fn ->
        A.new!([0, 0, sign], %{"joints" => [joint([0, 0, 1], -170, 170)]})
      end
    end

    d = drive([joint([0, 0, 1], -170, 170, 170)])
    assert {[-170.0], _, _, true, false} = A.solve(d, {-1, -0.017, 0}, A.initial(d))

    state =
      Enum.reduce(1..20, A.initial(d), fn i, state ->
        s = unit({-1, if(rem(i, 2) == 0, do: 0.017, else: -0.017), 0})
        step = A.advance(d, state, s, 30)
        assert step.final == [{170.0, 0.0}]
        step.final
      end)

    assert A.advance(d, state, unit({-1, -1, 0}), 60).final == [{-135.0, 0.0}]

    polar =
      A.new!([0, 0, 1], %{"joints" => [joint([0, 0, 1], -170, 170), joint([0, 1, 0], -180, 180)]})

    assert {[_, _], _, _, false, false} = A.solve(polar, {1, 0, 0}, A.initial(polar))
  end

  test "reversals and brake-to-hold preserve rate, travel and continuous joins" do
    d = drive([joint([0, 0, 1], -70, 70)])

    rows =
      A.timeline(d, [
        {0, 4, {0, 1, 0}, nil},
        {4, 16, {0, -1, 0}, nil},
        {16, 25, {1, 0, 0}, %{"kind" => "hold"}},
        {25, 50, {1, 0, 0}, %{"kind" => "park"}}
      ])

    for {a, b, [m]} <- rows do
      for t <- [elem(m, 5), elem(m, 6), elem(m, 7), b - a], t > 0 and t <= b - a do
        {x, v, _, _} = A.at(m, t - 1.0e-11)
        {:ok, [{y, w, _, _}]} = A.evaluate(rows, a + t)
        assert_in_delta x, y, 1.0e-9
        assert_in_delta v, w, 1.0e-9
      end

      {v, a_max} = A.peaks(m, b - a)
      assert v <= 10 and a_max <= 2
    end

    for i <- 0..5000 do
      {:ok, [{x, v, a, _}]} = A.evaluate(rows, i / 100)
      assert abs(x) <= 70 and abs(v) <= 10 and abs(a) <= 2
    end

    assert {:ok, [{+0.0, +0.0, +0.0, :rest}]} = A.evaluate(rows, 50)
  end
end
