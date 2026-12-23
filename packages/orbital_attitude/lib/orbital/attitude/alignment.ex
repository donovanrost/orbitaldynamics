defmodule Orbital.Attitude.Alignment do
  @moduledoc "Constrained roll and body-to-payload mounting."
  alias Orbital.Foundation.{Arguments, Pointing, Quaternion, Vector3}
  @doc "Orientation with +Z along direction and +X along the projected inertial roll reference."
  def from_direction(direction, reference) do
    z = Arguments.unit!(direction, "pointing direction")
    reference = Arguments.unit!(reference, "roll reference")
    projection = Vector3.subtract(reference, Vector3.scale(z, Vector3.dot(reference, z)))

    if Vector3.norm(projection) < 1.0e-8 do
      {:unknown, :roll_reference_singular}
    else
      x = Arguments.unit!(projection, "roll projection")
      y = Vector3.cross(z, x)
      {:ok, Quaternion.from_axes(x, y, z)}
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
end
