defmodule Orbital.Attitude.Alignment do
  @moduledoc "Constrained roll and body-to-payload mounting."
  alias Orbital.Foundation.{Arguments, Pointing, Quaternion, Vector3}
  @doc "Orientation with +Z along direction and +X along the projected inertial roll reference."
  def from_direction(direction, reference) do
    z = Arguments.unit!(direction, "pointing direction")
    reference = Arguments.unit!(reference, "roll reference")
    with {:ok, x, y, _, _} <- axes(z, reference), do: {:ok, Quaternion.from_axes(x, y, z)}
  end

  @doc false
  def axes(z, reference) do
    cosine = Vector3.dot(z, reference)
    projection = Vector3.subtract(reference, Vector3.scale(z, cosine))
    sine = Vector3.norm(projection)

    if sine < 1.0e-8 do
      {:unknown, :roll_reference_singular}
    else
      x = Vector3.scale(projection, 1 / sine)
      {:ok, x, Vector3.cross(z, x), cosine, sine}
    end
  end

  def from_direction(direction, frame, configuration) do
    Arguments.fields!(
      configuration,
      ~w(body_to_payload_quaternion roll_reference_inertial),
      "pointing configuration"
    )

    mount = Quaternion.new!(configuration["body_to_payload_quaternion"])

    with {:ok, payload_to_inertial} <-
           from_direction(direction, configuration["roll_reference_inertial"]) do
      {:ok, Pointing.new!(frame, Quaternion.multiply(payload_to_inertial, mount))}
    end
  end

  @doc "Mounted payload +Z in body axes."
  def boresight(mount),
    do: Quaternion.rotate(Quaternion.inverse(Quaternion.new!(mount)), {0, 0, 1})

  @doc "Achieved inertial pointing error in degrees."
  def error_deg(q, axis, target) do
    actual = Quaternion.rotate(q, axis)

    :math.atan2(Vector3.norm(Vector3.cross(actual, target)), Vector3.dot(actual, target)) * 180 /
      :math.pi()
  end
end
