defmodule OrbitalDynamics.Timeline.ActivityNumericValuePolicy do
  @moduledoc false

  alias OrbitalDynamics.Artifact.Encoding

  def numeric_triplet([x, y, z]) do
    triplet = Enum.map([x, y, z], &Encoding.numeric_value/1)

    if Enum.all?(triplet, &is_number/1), do: triplet, else: nil
  end

  def numeric_triplet(_value), do: nil

  def vector_norm(nil), do: nil

  def vector_norm([x, y, z]) do
    :math.sqrt(x * x + y * y + z * z)
  end
end
