defmodule Orbital.MissionAnalysis.Motion.RigidBody do
  @moduledoc "Ideal rigid-body torque demand in declared body axes; no wheel allocation, stored wheel momentum or external disturbances."
  alias Orbital.Foundation.Arguments
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180

  alias Orbital.MissionAnalysis.Motion.Inertia

  def new!(%{inertia_tensor_kg_m2: j, max_body_torque_nm: cap} = c) when map_size(c) == 2 do
    capacity = Arguments.vector!(cap, "body torque capacity Nm")

    unless Enum.all?(Tuple.to_list(capacity), &(&1 > 0)),
      do: raise(ArgumentError, "body torque capacities must be positive")

    %{inertia_tensor_kg_m2: Inertia.new!(j), max_body_torque_nm: capacity}
  end

  def new!(_), do: raise(ArgumentError, "rigid_body must be an explicit model map")

  def describe(c),
    do: %{
      "model" => "ideal_body_euler_torque.v2",
      "frame" => "body",
      "inertia_tensor_kg_m2" => Inertia.list(c.inertia_tensor_kg_m2),
      "max_body_torque_nm" => Tuple.to_list(c.max_body_torque_nm),
      "equation" => "tau_body = I alpha_body + omega_body cross (I omega_body)",
      "assumptions" => [
        "constant inertia expressed in body axes about the center of mass",
        "symmetric independent positive/negative torque limits on each body axis",
        "zero external disturbance torque and no rotor angular momentum coupling",
        "no actuator allocation, power dependence, wheel-speed/momentum, flexible-body or jerk limits"
      ]
    }

  def at(pose, c) do
    q = Q.new!(pose["quaternion_wxyz"])

    w =
      pose["angular_velocity_inertial_deg_s"]
      |> Arguments.vector!("angular velocity")
      |> V.scale(@rad)
      |> then(&Q.rotate(Q.inverse(q), &1))

    a =
      pose["angular_acceleration_inertial_deg_s2"]
      |> Arguments.vector!("angular acceleration")
      |> V.scale(@rad)
      |> then(&Q.rotate(Q.inverse(q), &1))

    torque =
      V.add(
        Inertia.mul(c.inertia_tensor_kg_m2, a),
        V.cross(w, Inertia.mul(c.inertia_tensor_kg_m2, w))
      )

    required = torque |> Tuple.to_list() |> Enum.map(&abs/1)
    margins = Enum.zip_with(Tuple.to_list(c.max_body_torque_nm), required, &(&1 - &2))

    %{
      "status" => if(Enum.all?(margins, &(&1 >= 0)), do: "supported", else: "violated"),
      "required_body_torque_nm" => Tuple.to_list(torque),
      "absolute_body_torque_nm" => required,
      "capacity_body_torque_nm" => Tuple.to_list(c.max_body_torque_nm),
      "margin_body_torque_nm" => margins,
      "frame" => "body",
      "epoch_s" => pose["epoch_s"]
    }
  end

  @doc "Endpoint envelope for the generated fixed-axis, constant-acceleration phases, including both sides of acceleration switches."
  def transition(plan, c) do
    assessments =
      plan["phases"]
      |> Enum.filter(&(&1["ends_after_s"] > &1["starts_after_s"]))
      |> Enum.flat_map(fn p ->
        w = List.to_tuple(p["angular_velocity_inertial_deg_s"])
        a = List.to_tuple(p["angular_acceleration_inertial_deg_s2"])
        # Generated brake/slew/ramp phases have a fixed rotation axis. In these
        # phases the body components of alpha are constant and the gyro term is
        # affine in speed squared, so each component's extrema occur at endpoints.
        unless V.norm(V.cross(w, a)) <= 1.0e-12 * max(1, V.norm(w) * V.norm(a)),
          do:
            raise(
              ArgumentError,
              "rigid-body phase envelope requires collinear rate and acceleration"
            )

        duration = p["ends_after_s"] - p["starts_after_s"]

        for {dt, side} <- [{0.0, "start"}, {duration, "end"}] do
          pose = %{
            "epoch_s" => plan["source_epoch_s"] + p["starts_after_s"] + dt,
            "quaternion_wxyz" => p["quaternion_wxyz"],
            "angular_velocity_inertial_deg_s" => V.add(w, V.scale(a, dt)) |> Tuple.to_list(),
            "angular_acceleration_inertial_deg_s2" => p["angular_acceleration_inertial_deg_s2"]
          }

          pose =
            if p["source_phase"] do
              k =
                Orbital.MissionAnalysis.Motion.kinematics_at_phase(
                  p,
                  plan["source_epoch_s"],
                  pose["epoch_s"]
                )

              %{
                pose
                | "quaternion_wxyz" => Tuple.to_list(k.quaternion),
                  "angular_velocity_inertial_deg_s" => Tuple.to_list(k.angular_velocity_deg_s),
                  "angular_acceleration_inertial_deg_s2" =>
                    Tuple.to_list(k.angular_acceleration_deg_s2)
              }
            else
              pose
            end

          # Rotation about the phase axis leaves its body components unchanged;
          # the initial quaternion therefore transforms both endpoint vectors.
          at(pose, c) |> Map.merge(%{"phase" => p["kind"], "side" => side})
        end
      end)

    peak =
      for axis <- 0..2,
          do:
            Enum.reduce(assessments, 0.0, &max(Enum.at(&1["absolute_body_torque_nm"], axis), &2))

    margins = Enum.zip_with(Tuple.to_list(c.max_body_torque_nm), peak, &(&1 - &2))

    %{
      "status" => if(Enum.all?(margins, &(&1 >= 0)), do: "supported", else: "violated"),
      "coverage" => "fixed_axis_phase_endpoint_envelope",
      "frame" => "body",
      "maximum_absolute_body_torque_nm" => peak,
      "capacity_body_torque_nm" => Tuple.to_list(c.max_body_torque_nm),
      "minimum_margin_body_torque_nm" => margins,
      "first_violation" => Enum.find(assessments, &(&1["status"] == "violated")) || :null,
      "phase_endpoint_count" => length(assessments),
      "phase_endpoints" => assessments
    }
  end
end
