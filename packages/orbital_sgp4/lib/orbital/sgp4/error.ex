defmodule Orbital.Sgp4.Error do
  @moduledoc "Propagation failure at an offset in calendar UTC minutes. Codes 1–6 follow Vallado."
  defstruct [:reason, :code, :tsince_min]

  @reasons %{
    1 => :mean_eccentricity,
    2 => :mean_motion,
    3 => :perturbed_eccentricity,
    4 => :semilatus_rectum,
    6 => :decayed,
    254 => :non_finite_state,
    255 => :time_out_of_range
  }
  def result(code, minutes) when is_integer(code),
    do: {:error, %__MODULE__{reason: Map.fetch!(@reasons, code), code: code, tsince_min: minutes}}

  def invalid(reason), do: {:error, %__MODULE__{reason: reason}}
end
