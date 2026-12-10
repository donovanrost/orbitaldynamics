defmodule Orbital.MissionAnalysis.Motion.ConeTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.MissionAnalysis.Motion
  alias Orbital.MissionAnalysis.Path.Checks.Angular
  alias Orbital.Astro.SphericalScene

  defmodule MovingSun do
    def at(epoch, {frame, rate}) do
      theta = epoch.seconds_since_j2000 * rate

      {:ok,
       %{
         epoch: epoch,
         frame: frame,
         sun_direction: {:math.cos(theta), :math.sin(theta), 0},
         rotation_angle_rad: 0
       }}
    end

    def describe(_), do: %{}
    def sun_direction_rate_bound({_, rate}, _), do: {:ok, abs(rate)}
  end

  defp phase(w, a, t),
    do: %{
      "kind" => "brake",
      "starts_after_s" => 0,
      "ends_after_s" => t,
      "quaternion_wxyz" => [1, 0, 0, 0],
      "angular_velocity_inertial_deg_s" => [0, 0, w],
      "angular_acceleration_inertial_deg_s2" => [0, 0, a]
    }

  test "closed extrema on accelerating and braking arcs agree with dense direct rotation across multiple turns" do
    axis = {0.6, 0, 0.8}
    ref = {0, 0.8, 0.6}

    for p <- [phase(0, 10, 15), phase(150, -10, 15), phase(-150, 10, 15)] do
      {lo, hi} = Motion.Cone.extrema(p, 0, axis, ref)

      angles =
        for i <- 0..10000 do
          k = Motion.phase_at(p, 15 * i / 10000)
          v = Q.rotate(k.quaternion, axis)
          :math.atan2(V.norm(V.cross(v, ref)), V.dot(v, ref)) * 180 / :math.pi()
        end

      assert_in_delta lo, Enum.min(angles), 0.0001
      assert_in_delta hi, Enum.max(angles), 0.0001
    end
  end

  test "moving Sun decisions enclose the actual angular range and fall back near a threshold" do
    frame = Frame.new!(:toy, :toy, :inertial)
    body = CentralBody.new!(:toy, 1, equatorial_radius_km: 1, j2: 0)

    sampler = fn t ->
      {:ok, StateVector.new!({2, 0, 0}, {0, 0, 0}, Epoch.new!(t, :tai), frame)}
    end

    :rand.seed(:exsss, {41, 87, 12})

    for _ <- 1..10 do
      rate = :rand.uniform() * 0.015
      scene = SphericalScene.new!(body, frame, :tai, {MovingSun, {frame, rate}})
      p = phase(20, -2, 10)
      session = %{scene: scene, kind: "sun", axis: {0, 1, 0}, low: 0, high: 180}

      angles =
        for n <- 0..400 do
          t = n / 40
          k = Motion.phase_at(p, t)
          axis = Q.rotate(k.quaternion, session.axis)
          ref = {:math.cos(t * rate), :math.sin(t * rate), 0}
          :math.atan2(V.norm(V.cross(axis, ref)), V.dot(axis, ref)) * 180 / :math.pi()
        end

      for low <- [30, 90, 145] do
        case Angular.phase_check(%{session | low: low}, p, 0, sampler) do
          {:continuous, "supported", bounds} ->
            assert Enum.min(angles) >= bounds["lower_angle_deg"]
            assert Enum.max(angles) <= bounds["upper_angle_deg"]
            assert bounds["lower_angle_deg"] >= low

          {:continuous, "violated", _} ->
            assert Enum.min(angles) < low

          :sampled ->
            :ok
        end
      end

      # At phase start the separation is exactly 90 degrees; a symmetric
      # bound around the frozen reference cannot prove this inclusive threshold.
      assert :sampled == Angular.phase_check(%{session | low: 90}, p, 0, sampler)
    end
  end

  test "a guard band filters threshold roundoff and physical angle bounds remain closed" do
    session = %{
      axis: {1, 0, 0},
      direction: {0, 1, 0},
      kind: "inertial",
      low: 90 - 1.0e-11,
      high: 180
    }

    assert :sampled = Angular.phase_check(session, phase(0, 0, 1), 0, nil)

    assert {:continuous, "supported", bounds} =
             Angular.phase_check(
               %{session | low: 0, direction: {1, 0, 0}},
               phase(0, 0, 1),
               0,
               nil
             )

    assert bounds["lower_angle_deg"] == 0
  end

  test "long, slowly reversing or noncollinear motion cannot acquire a fixed-axis certificate" do
    for p <- [
          phase(1.0e-8, -2.0e-16, 1.0e8),
          Map.put(phase(1.0e-8, 0, 1.0e8), "angular_acceleration_inertial_deg_s2", [1.0e-16, 0, 0]),
          phase(1, 0, 0)
        ] do
      assert :unknown = Motion.Cone.extrema(p, 0, {1, 0, 0}, {0, 1, 0})
    end
  end

  test "generated transition bounds enclose independent sampled rule evaluations" do
    :rand.seed(:exsss, {71, 54, 19})
    frame = Frame.new!(:toy, :toy, :inertial)
    state = StateVector.new!({2, 0, 0}, {0, 0, 0}, Epoch.new!(0, :tai), frame)
    axis = {0.6, 0, 0.8}
    session = %{kind: "inertial", axis: axis, direction: {0, 0.8, 0.6}, low: 0, high: 180}

    for _ <- 1..16 do
      q = Q.increment({:rand.uniform() * 180, :rand.uniform() * 90, :rand.uniform() * 360})

      source = %{
        "epoch_s" => 0,
        "quaternion_wxyz" => [1, 0, 0, 0],
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      }

      dest = %{source | "epoch_s" => 300, "quaternion_wxyz" => Tuple.to_list(q)}

      {:ok, plan} =
        Motion.transition(source, dest, %{max_rate_deg_s: 2, max_accel_deg_s2: 0.5, settling_s: 1})

      for phase <- plan["phases"],
          phase["ends_after_s"] > phase["starts_after_s"],
          {:continuous, "supported", bounds} <- [Angular.phase_check(session, phase, 0, nil)] do
        for i <- 0..256 do
          elapsed = (phase["ends_after_s"] - phase["starts_after_s"]) * i / 256

          pose =
            Orbital.Foundation.Pointing.new!(frame, Motion.phase_at(phase, elapsed).quaternion)

          {:ok, result} = Angular.evaluate(state, pose, %{}, session)
          angle = result.metrics["angle_deg"]
          assert angle >= bounds["lower_angle_deg"] and angle <= bounds["upper_angle_deg"]
        end
      end
    end
  end
end
