defmodule Orbital.Foundation.Maneuver.FiniteBurn do
  @moduledoc """
  A scheduled constant-thrust maneuver. Thrust is in newtons, specific impulse
  and duration in seconds. The direction is expressed in the declared axes
  and its magnitude does not affect the applied thrust.
  """
  alias Orbital.Foundation.{Arguments, Epoch, Vector3}

  @enforce_keys [:id, :epoch, :duration_s, :thrust_n, :isp_s, :direction, :axes]
  defstruct @enforce_keys
  @type t :: %__MODULE__{}

  def new!(id, %Epoch{} = epoch, duration_s, thrust_n, isp_s, direction, axes) do
    if id in [nil, ""], do: raise(ArgumentError, "maneuver id is required")

    unless axes in [:inertial, :ric, :rtn, :vnc, :tnw, :lvlh],
      do: raise(ArgumentError, "invalid maneuver axes")

    direction = Arguments.vector!(direction, :direction)
    if Vector3.norm(direction) == 0, do: raise(ArgumentError, "direction must be nonzero")

    %__MODULE__{
      id: id,
      epoch: epoch,
      duration_s: Arguments.positive!(duration_s, :duration_s),
      thrust_n: Arguments.positive!(thrust_n, :thrust_n),
      isp_s: Arguments.positive!(isp_s, :isp_s),
      direction: direction,
      axes: axes
    }
  end
end
