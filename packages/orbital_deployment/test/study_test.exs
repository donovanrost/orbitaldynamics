defmodule Orbital.Deployment.StudyTest do
  use ExUnit.Case, async: true
  import DeploymentCases
  alias Orbital.Deployment
  alias Orbital.Deployment.{Orbit, Input, Weather, Drift, Replay}
  @day 86400

  test "exact Kepler outbound and return legs and asymptotic cost" do
    input =
      input("propulsive", [45], 550)
      |> Map.merge(%{
        "drag" => false,
        "j2" => false,
        "deadlines_s" => [50 * @day],
        "drift_altitudes_km" => [549]
      })

    result = Deployment.study!(input, replay: false)
    [plan] = result["craft"]
    mu = Orbit.mu()
    a = Orbit.radius() + 550
    b = a - 1
    n = :math.sqrt(mu / a ** 3)
    drift = :math.sqrt(mu / b ** 3)
    leg = :math.pi() * :math.sqrt(((a + b) / 2) ** 3 / mu)
    coast = (:math.pi() / 4 - 2 * (:math.pi() - leg * n)) / (drift - n)

    dv =
      2 *
        (:math.sqrt(mu / a) * (1 - :math.sqrt(2 * b / (a + b))) +
           :math.sqrt(mu / b) * (:math.sqrt(2 * a / (a + b)) - 1))

    assert_in_delta plan["time_s"] / (coast + 2 * leg), 1, 1.0e-7
    assert_in_delta plan["delta_v_m_s"] / (1000 * dv), 1, 1.0e-7
    assert_in_delta dv * plan["time_s"] / (2 / 3 * a * :math.pi() / 4), 1, 0.01
    assert length(plan["impulses"]) == 4
    assert JSON.decode!(JSON.encode!(result)) == result
  end

  test "two deadlines choose different propulsive costs, with a sampled separation veto" do
    input =
      input("propulsive", [2, 5])
      |> Map.merge(%{
        "drag" => false,
        "deadlines_s" => [1000, @day, 10 * @day],
        "min_separation_km" => 0.1
      })

    result = Deployment.study!(input)
    assert result["status"] == "separation_violation"
    [miss, fast, slow] = result["trade"]
    assert miss["status"] == "infeasible"
    assert fast["delta_v_m_s"] > slow["delta_v_m_s"]
    assert hd(result["replays"])["max_phase_error_deg"] < 0.01

    assert Deployment.study!(Map.put(input, "objective", "time"))["fleet"][
             "makespan_s"
           ] <= @day
  end

  test "nonzero node drift is screened jointly with phase" do
    input =
      input("propulsive", [5])
      |> Map.merge(%{
        "drag" => false,
        "drift_altitudes_km" => [449],
        "node_tolerance_deg" => 0.001
      })

    path = ["design", "shells", Access.at(0), "planes", Access.at(0), "raan_deg"]
    assert Deployment.study!(input)["status"] == "infeasible"
    r = Deployment.study!(put_in(input, path, 359.99006))
    assert r["status"] == "complete"
    assert abs(hd(r["craft"])["predicted"]["raan_error_deg"]) < 0.0001
    [row] = hd(r["replays"])["craft"]
    assert abs(row["raan_error_deg"]) < 0.001
    assert abs(row["phase_error_deg"]) < 0.01
  end

  test "impulsive replay with drag captures secular phase advance" do
    r = Deployment.study!(input("propulsive", [45]))
    [plan] = r["craft"]
    assert plan["drift_decay_km"] > 0
    assert plan["drag_phase_deg"] > 0.5
    assert hd(r["replays"])["max_phase_error_deg"] < 0.1 * plan["drag_phase_deg"]
  end

  test "Cartesian RTN release at staggered epochs preserves actual states" do
    input = input("drag", [0, 1])
    c = Input.prepare(input, [])
    s = hd(c.craft).state

    cart = %{
      "position_km" => Tuple.to_list(s.position_km),
      "velocity_km_s" => Tuple.to_list(s.velocity_km_s)
    }

    input = Map.put(input, "release", cart)
    matched = Input.prepare(input, [])
    assert_in_delta hd(matched.craft).a, hd(c.craft).a, 0.001
    assert_in_delta Orbit.wrap(hd(matched.craft).u), 0, 0.001
    [a, b] = input["craft"]

    dispersed =
      Input.prepare(
        Map.put(input, "craft", [Map.put(a, "rtn_m_s", [0, 0.1, 0]), Map.put(b, "release_s", 20)]),
        []
      )

    [first, last] = dispersed.craft
    assert first.a - last.a > 0.15
    assert first.state.epoch == last.state.epoch

    for dv <- [[0, 200, 0], [0, 0, 50]] do
      assert_raise ArgumentError, fn ->
        Input.prepare(Map.put(input, "craft", [Map.put(a, "rtn_m_s", dv), b]), [])
      end
    end
  end

  test "altitude and propulsion limits forbid capture" do
    input = input("propulsive", [5])

    assert Deployment.study!(put_in(input, ["craft", Access.at(0), "capacity_m_s"], 0))["status"] ==
             "infeasible"

    assert Deployment.study!(Map.put(input, "floor_km", 460))["status"] == "infeasible"
  end

  test "nominal drag windows include an interior pulse and meet a common radius" do
    r = Deployment.study!(input("drag", [0, 2, 4, 6]), replay: false)
    assert r["status"] == "planned"

    assert Enum.all?(r["craft"], fn row ->
             [s, e] = row["high_window_s"]

             s > 0 and s < e and e < 10 * @day and
               abs(row["predicted"]["phase_error_deg"]) < 1.0e-6 and
               row["predicted"]["relative_a_km"] == 0
           end)

    assert Deployment.study!(Map.put(input("drag", [0, 180]), "deadlines_s", [@day]))["status"] ==
             "infeasible"
  end

  test "zero legs, subset selection and custom constant indices" do
    original = input("propulsive", [0, 5])

    input =
      Map.merge(original, %{
        "slots" => [["leo", 0, 0]],
        "craft" => [hd(original["craft"])],
        "drift_altitudes_km" => [450],
        "forecast" => [130, 125, 10]
      })

    report = Deployment.study!(input)
    assert report["status"] == "complete"
    assert report["fleet"]["makespan_s"] == 0
    assert hd(report["craft"])["impulses"] == []
    assert report["forecast"]["identity"]["f107a"] == 125
    assert_raise ArgumentError, fn -> Deployment.study!(Map.put(input, "anchor", "relative")) end
  end

  test "drag dispersion straddling the meridian is equivalent to signed phase" do
    input = input("drag", [359, 1])
    [one, two] = input["craft"]
    two = Map.merge(two, %{"mass_kg" => 5.1, "altitude_offset_km" => 0.02})

    for phase <- [359.99, -0.01] do
      r =
        Deployment.study!(Map.put(input, "craft", [Map.put(one, "phase_offset_deg", phase), two]),
          replay: false
        )

      assert r["status"] == "planned"
      assert Enum.all?(r["craft"], &(abs(&1["predicted"]["phase_error_deg"]) < 1.0e-6))
    end
  end

  test "horizon probes reduce time and retain the declared trade rows" do
    input =
      input("drag", [0, 2, 4, 6])
      |> Map.merge(%{"deadlines_s" => [@day, 10 * @day], "refine_s" => 1800})

    r = Deployment.study!(input, replay: false)
    [miss, hit, original] = r["trade"]
    assert miss["status"] == "infeasible"
    assert hit["refined"] and hit == r["fleet"]
    assert hit["makespan_s"] < original["makespan_s"]
    fixed = Deployment.study!(Map.put(input, "refine_s", 0), replay: false)
    assert fixed["fleet"] == original
  end

  test "two planes require the correct signs of nodal drift" do
    p =
      input("propulsive", [5, 355])
      |> Map.merge(%{
        "drag" => false,
        "node_tolerance_deg" => 0.001,
        "drift_altitudes_km" => [449, 451]
      })

    planes = [
      %{"raan_deg" => 359.99006, "phases_deg" => [5]},
      %{"raan_deg" => 0.00994, "phases_deg" => [355]}
    ]

    r = Deployment.study!(put_in(p, ["design", "shells", Access.at(0), "planes"], planes))
    assert r["status"] == "complete"

    assert Map.new(r["craft"], &{&1["slot"]["plane"], &1["drift_altitude_km"]}) == %{
             0 => 449.0,
             1 => 451.0
           }

    for row <- hd(r["replays"])["craft"] do
      assert abs(row["raan_error_deg"]) < 0.001
      assert abs(row["phase_error_deg"]) < 0.01
    end
  end

  @tag :integration
  @tag timeout: 180_000
  test "mean decay at two altitudes and three-day differential phase against numerical arcs" do
    for h <- [400, 500], drag <- [true, false] do
      days = if drag, do: 5, else: 3
      t = days * @day

      input =
        input("propulsive", [0], h)
        |> Map.merge(%{
          "drag" => drag,
          "deadlines_s" => [t],
          "drift_altitudes_km" => [h + 10],
          "release" => %{"altitude_km" => h + 10, "phase_deg" => 0, "raan_deg" => 0}
        })

      c = Input.prepare(input, [])
      c = Map.put(c, :table, Weather.table(c))
      [[{_, _, pieces}]] = Drift.prepare(c)
      {_, end_state, _} = List.last(pieces)
      [v] = Replay.run(c, [%{burns: [], t: t}], c.forecast, []).states

      if drag do
        assert_in_delta (hd(c.craft).a - end_state.a) / (hd(c.craft).a - v.a), 1, 0.05
      else
        predicted = (elem(Orbit.rates(c.m, hd(c.craft).a), 0) - c.m.u) * t
        assert_in_delta Orbit.wrap(v.u - c.m.u * t) / predicted, 1, 0.005
      end
    end
  end

  @tag :integration
  @tag timeout: 240_000
  test "nominal capture, failed low-density recovery and improved high-density spacing" do
    r = Deployment.study!(DeploymentCases.sensitivity())
    [nominal, _, _, low, high, updated] = r["replays"]
    assert nominal["max_phase_error_deg"] < 0.5
    assert Enum.all?(nominal["craft"], &(abs(&1["relative_a_km"]) < 0.1))
    assert low["status"] == "insufficient_authority"
    assert updated["status"] == "complete"
    assert length(updated["history"]) == 3
    assert updated["max_phase_error_deg"] < high["max_phase_error_deg"] / 2
  end
end
