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
          {:continuous, "supported"} -> assert Enum.min(angles) >= low
          {:continuous, "violated"} -> assert Enum.min(angles) < low
          :sampled -> :ok
        end
      end

      # At phase start the separation is exactly 90 degrees; a symmetric
      # bound around the frozen reference cannot prove this inclusive threshold.
      assert :sampled == Angular.phase_check(%{session | low: 90}, p, 0, sampler)
    end
  end
end
