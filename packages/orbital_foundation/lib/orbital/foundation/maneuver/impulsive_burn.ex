defmodule Orbital.Foundation.Maneuver.ImpulsiveBurn do
  @moduledoc """
  Instantaneous velocity change at a declared epoch.

  The velocity increment uses the declared axes at the instant before the burn.
  Supplying specific impulse in seconds enables propellant accounting.
  """

  alias Orbital.Foundation.{Arguments, Epoch, Frame, Vector3}

  @enforce_keys [:id, :epoch, :delta_v_km_s, :axes]
  defstruct [:id, :epoch, :delta_v_km_s, :axes, :isp_s]

  @type t :: %__MODULE__{
          id: atom() | String.t(),
          epoch: Epoch.t(),
          delta_v_km_s: Vector3.t(),
          axes: Frame.t() | atom(),
          isp_s: number() | nil
        }

  @doc """
  Creates an impulsive burn.
  """
  def new!(id, %Epoch{} = epoch, delta_v_km_s, frame, opts \\ []) do
    unless Keyword.keyword?(opts) and Keyword.keys(opts) -- [:isp_s] == [],
      do: raise(ArgumentError, "invalid impulsive burn options")

    cond do
      id in [nil, ""] ->
        raise ArgumentError, "maneuver id is required"

      not Vector3.valid?(delta_v_km_s) ->
        raise ArgumentError, "delta_v_km_s must be a numeric {x, y, z} tuple"

      not (is_struct(frame, Frame) or frame in [:inertial, :ric, :rtn, :vnc, :tnw, :lvlh]) ->
        raise ArgumentError, "invalid maneuver axes"

      true ->
        %__MODULE__{
          id: id,
          epoch: epoch,
          delta_v_km_s: delta_v_km_s,
          isp_s: if(opts[:isp_s] != nil, do: Arguments.positive!(opts[:isp_s], :isp_s)),
          axes: frame
        }
    end
  end

  @doc """
  Metadata for trajectory assumptions and reports.
  """
  def assumptions(%__MODULE__{} = burn) do
    %{
      id: burn.id,
      type: :impulsive_burn,
      epoch_s: burn.epoch.seconds_since_j2000,
      epoch_scale: burn.epoch.scale,
      delta_v_km_s: burn.delta_v_km_s,
      delta_v_magnitude_km_s: Vector3.norm(burn.delta_v_km_s),
      frame: if(is_struct(burn.axes, Frame), do: burn.axes.name, else: burn.axes)
    }
  end
end
