defmodule Orbital.MissionAnalysis.PowerAwareWaitTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Quaternion, Vector3}
  alias Orbital.MissionAnalysis.{Attitude.IdlePose, Motion}
  alias Orbital.MissionAnalysis.Motion.SavedMotion

  @wait %{
    "entry_s" => 2,
    "exit_s" => 3,
    "minimum_dwell_s" => 10,
    "hold_mode" => "standby",
    "switch_mode" => "switch",
    "initial_mode" => "active"
  }
  @limits %{max_rate_deg_s: 10, max_accel_deg_s2: 5, settling_s: 1, wait_policy: @wait}

  defp pose(t, angle, rate \\ 0),
    do: %{
      "epoch_s" => t,
      "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, angle})),
      "angular_velocity_inertial_deg_s" => [0, 0, rate]
    }

  defp continuity(plan) do
    phases = Enum.filter(plan["phases"], &(&1["ends_after_s"] > &1["starts_after_s"]))
    assert hd(phases)["starts_after_s"] == 0
    assert_in_delta List.last(phases)["ends_after_s"], plan["available_s"], 1.0e-10

    for [left, right] <- Enum.chunk_every(phases, 2, 1, :discard) do
      assert_in_delta left["ends_after_s"], right["starts_after_s"], 1.0e-10
      origin = plan["source_epoch_s"]
      previous = Motion.kinematics_at_phase(left, origin, origin + left["ends_after_s"])
      assert Quaternion.distance_deg(previous.quaternion, right["quaternion_wxyz"]) < 1.0e-9

      assert Vector3.norm(
               Vector3.subtract(
                 previous.angular_velocity_deg_s,
                 List.to_tuple(right["angular_velocity_inertial_deg_s"])
               )
             ) < 1.0e-9
    end
  end

  test "a wait pays both switch windows and the minimum dwell before taking standby" do
    for {gap, placement} <- [
          {15.99999, "in_place_active"},
          {16, "in_place_standby"},
          {16.00001, "in_place_standby"}
        ] do
      assert {:ok, plan} = Motion.transition(pose(0, 0), pose(gap, 0), @limits)
      assert plan["hold_placement"] == placement
      continuity(plan)

      if placement == "in_place_standby" do
        [entry, dwell, exit] = Enum.filter(plan["phases"], & &1["mode_window"])

        assert Enum.map([entry, dwell, exit], & &1["mode_name"]) == [
                 "switch",
                 "standby",
                 "switch"
               ]

        assert entry["ends_after_s"] == 2
        assert dwell["ends_after_s"] - dwell["starts_after_s"] >= 10
        assert exit["ends_after_s"] - exit["starts_after_s"] == 3
      end
    end
  end

  test "parking reserves both maneuvers, two settles and both switches at the threshold" do
    # Each triangular 20-degree slew takes 4 s at 5 degrees/s².
    wait =
      Map.merge(@wait, %{
        "park_quaternion_wxyz" => pose(0, 20)["quaternion_wxyz"],
        "park_minimum_dwell_s" => 40
      })

    limits = %{@limits | wait_policy: wait}

    for {gap, placement} <- [{54.99999, "in_place_standby"}, {55, "parked"}, {55.00001, "parked"}] do
      assert {:ok, plan} = Motion.transition(pose(0, 0), pose(gap, 0), limits)
      assert plan["hold_placement"] == placement
      continuity(plan)

      if placement == "parked" do
        assert plan["required_s"] == 15
        dwell = Enum.find(plan["phases"], &(&1["mode_window"] == "dwell"))

        assert Quaternion.distance_deg(dwell["quaternion_wxyz"], wait["park_quaternion_wxyz"]) <
                 1.0e-9

        first = dwell["starts_after_s"] + 1

        record = %{
          "source_plan" => plan,
          "starts_at_s" => first,
          "ends_at_s" => gap,
          "mode" => "active",
          "strict" => true
        }

        clipped = SavedMotion.clip(record)
        assert hd(clipped["phases"])["mode_name"] == "standby"

        assert {:ok, resolved} =
                 SavedMotion.resolve(record, SavedMotion.pose(plan, first), pose(gap, 0), limits)

        assert Enum.map(resolved["phases"], & &1["mode_name"]) ==
                 Enum.map(clipped["phases"], & &1["mode_name"])
      end
    end

    source = Map.put(pose(60, -5, 2), "source_mode", "active")
    {:ok, moving} = Motion.transition(source, pose(300, 120, -4), limits)
    assert hd(moving["phases"])["mode_name"] == "active"
    assert moving["hold_placement"] == "parked"
    continuity(moving)
  end

  test "terminal switch follows braking and maintains the declared terminal mode in motion" do
    source = Map.put(pose(100, 0, 2), "source_mode", "active")
    dest = Map.put(pose(200, 90), "terminal_mode", "sleep")
    {:ok, plan} = Motion.transition(source, dest, @limits, :terminal)
    continuity(plan)
    [brake, switch | rest] = plan["phases"]
    assert brake["mode_name"] == "active"
    assert switch["mode_name"] == "switch"
    assert Enum.all?(rest, &(Map.get(&1, "mode_name", "sleep") == "sleep"))

    {:ok, parked} =
      Motion.transition(Map.put(source, "source_mode", "sleep"), dest, @limits, :terminal)

    refute Enum.any?(parked["phases"], & &1["mode_window"])
  end

  test "a single panel clips to the limb cone, resolving parallel Sun and roll references" do
    states = [%{position_km: {2, 0, 0}, velocity_km_s: {0, 1, 0}}]

    for beta <- [0, 30, 75, 90] do
      b = beta * :math.pi() / 180
      sun = {:math.cos(b), 0, :math.sin(b)}
      {pose, evidence} = IdlePose.resolve!(states, 1, sun, {1, 0, 0}, {0, 0, 1}, sun, 0, 0)
      tilt = min(90 - beta, 60)
      assert_in_delta evidence["tilt_deg"], tilt, 1.0e-10

      assert_in_delta Vector3.dot(Quaternion.rotate(pose, {1, 0, 0}), sun),
                      :math.sin((beta + tilt) * :math.pi() / 180),
                      1.0e-10
    end
  end
end
