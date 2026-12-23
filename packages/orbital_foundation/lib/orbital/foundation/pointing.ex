defmodule Orbital.Foundation.Pointing do
  @moduledoc "One required body-to-inertial orientation in an explicit frame."
  alias Orbital.Foundation.{Frame, Quaternion}
  @enforce_keys [:frame, :quaternion]
  defstruct @enforce_keys
  @type t :: %__MODULE__{}
  def new!(%Frame{} = frame, q), do: %__MODULE__{frame: frame, quaternion: Quaternion.new!(q)}
end
