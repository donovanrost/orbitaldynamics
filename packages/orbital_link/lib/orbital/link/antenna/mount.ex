defmodule Orbital.Link.Antenna.Mount do
  @moduledoc """
  Prepared active Hamilton rotation from a common body or ground frame into
  the antenna frame. Compose attitude and mounting rotations before preparing.
  Each row is an antenna basis axis expressed in the common frame.
  """
  alias Orbital.Foundation.{Quaternion, Vector3}
  @doc "Prepare a body-to-antenna quaternion for repeated samples."
  def prepare(q) do
    inv = Quaternion.inverse(Quaternion.new!(q))

    {Quaternion.rotate(inv, {1, 0, 0}), Quaternion.rotate(inv, {0, 1, 0}),
     Quaternion.rotate(inv, {0, 0, 1})}
  end

  @doc "Rotate a unit direction from the common frame into the antenna frame."
  def direction({x, y, z}, v), do: {Vector3.dot(x, v), Vector3.dot(y, v), Vector3.dot(z, v)}

  @doc "Antenna major-axis reference in the common frame, tilted from +X toward +Y."
  def reference({x, y, _}, tilt_deg) do
    angle = tilt_deg * (:math.pi() / 180)
    Vector3.add(Vector3.scale(x, :math.cos(angle)), Vector3.scale(y, :math.sin(angle)))
  end
end
