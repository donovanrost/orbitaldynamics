defmodule Orbital.MissionVerification.PlanValidation.ArrayGeometry do
  @moduledoc false
  alias Orbital.Foundation.{Arguments, Quaternion}
  alias Orbital.Foundation.Vector3, as: V

  # Reconstruct from the inner hinge out, using rotation-vector quaternions
  # independently of the producer's trigonometric normal calculation.
  def normal(panel, sample, q) do
    zero = Arguments.unit!(panel["normal_body"], "zero normal")
    joints = panel["drive"]["joints"]
    angles = sample["angles_deg"]
    rates = sample["rates_deg_s"]
    accels = sample["accelerations_deg_s2"]

    unless length(joints) in 1..2 and
             Enum.all?([angles, rates, accels], &(length(&1) == length(joints))),
           do: raise(ArgumentError, "array joint dimensions")

    n =
      List.foldr(Enum.zip([joints, angles, rates, accels]), zero, fn {j, x, v, a}, n ->
        unless x >= j["min_deg"] - 1.0e-9 and x <= j["max_deg"] + 1.0e-9 and
                 abs(v) <= j["max_rate_deg_s"] * (1 + 1.0e-12) and
                 abs(a) <= j["max_accel_deg_s2"] * (1 + 1.0e-12),
               do: raise(ArgumentError, "array joint limits")

        axis = Arguments.unit!(j["axis_body"], "axis")
        Quaternion.rotate(Quaternion.increment(V.scale(axis, x)), n)
      end)

    Quaternion.rotate(q, n)
  end

  def check(panel, obs, e, pose) do
    q = Quaternion.new!(e["quaternion_wxyz"])
    n = normal(panel, obs["drive"], q)
    s = Arguments.unit!(e["sun_direction_inertial"], "solar ray")

    (is_nil(pose) or Quaternion.distance_deg(q, pose["quaternion_wxyz"]) <= 1.0e-7) and
      V.norm(V.subtract(n, List.to_tuple(obs["normal_inertial"]))) < 1.0e-9 and
      abs(V.dot(n, s) - obs["incidence_cosine"]) < 1.0e-9
  end
end
