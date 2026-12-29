defmodule Orbital.Attitude.Dynamics.Result do
  @moduledoc """
  The profile, final state and history are simulated plant truth. Tracking
  assumes perfect knowledge of the plant. These outputs provide no evidence
  of attitude estimation accuracy. Diagnostic rows are indexed from zero.
  """
  @enforce_keys [:profile, :final_state, :summary, :history, :rotors, :count, :timings_us]
  defstruct @enforce_keys

  @doc "Read an output node. Torques are in body axes, H and external impulse are inertial."
  def at(%__MODULE__{history: <<>>}, _), do: raise(ArgumentError, "diagnostics disabled")

  def at(%__MODULE__{} = r, index) when is_integer(index) and index >= 0 and index < r.count do
    n = length(r.rotors)
    width = (31 + 3 * n) * 8
    <<epoch::float-native, _::binary>> = binary_part(hd(r.profile.segments).spans, index * 64, 64)

    [wx, wy, wz | rest] =
      for <<x::float-native <- binary_part(r.history, width * index, width)>>, do: x

    {h, rest} = Enum.split(rest, n)
    {demand, rest} = Enum.split(rest, n)
    {applied, rest} = Enum.split(rest, n)

    {command, rest} = vector(rest)
    {reaction, rest} = vector(rest)
    {gravity, rest} = vector(rest)
    {drag, rest} = vector(rest)
    {srp, rest} = vector(rest)
    {bias, [angle, rate | rest]} = vector(rest)
    {momentum, rest} = vector(rest)
    {impulse, [energy, defect]} = vector(rest)

    %{
      epoch_s: epoch,
      body_rate_rad_s: {wx, wy, wz},
      wheel_momentum_nms: h,
      wheel_speed_rad_s: Enum.zip_with(h, r.rotors, fn x, j -> if j > 0, do: x / j end),
      requested_wheel_nm: demand,
      applied_wheel_nm: applied,
      command_nm: command,
      reaction_nm: reaction,
      gravity_gradient_nm: gravity,
      drag_nm: drag,
      srp_nm: srp,
      bias_nm: bias,
      tracking_error_deg: angle,
      rate_error_deg_s: rate,
      momentum_inertial_nms: momentum,
      impulse_inertial_nms: impulse,
      locked_energy_j: energy,
      norm_defect: defect
    }
  end

  defp vector([x, y, z | rest]), do: {{x, y, z}, rest}
end
