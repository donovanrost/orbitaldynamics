defmodule Orbital.Astro.LocalOrbitalFrame do
  @moduledoc """
  Chief-centred CCSDS/SANA orbit-relative frames. RTN (also RIC) has radial,
  transverse and orbit-normal axes. CCSDS LVLH has axes T, −N, −R (Z nadir);
  Orekit's bare LVLH and some textbooks use RTN instead. VNC has velocity,
  momentum and co-normal axes; TNW has velocity, in-plane normal and momentum.

  The rows of `matrix` are local axes in chief-frame coordinates. `omega` is
  local angular velocity in local coordinates (rad/s). Inertial kinematics
  freeze the axes at this instant. Rotating kinematics differentiate the axes
  using the supplied chief acceleration in km/s² in the chief's frame.
  """
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.{Frame, StateVector}
  alias Orbital.Foundation.Vector3, as: V

  @enforce_keys [:chief, :matrix, :omega]
  defstruct @enforce_keys

  @inertial [
    Frame.gcrf(),
    Frame.earth_inertial_j2000(),
    Frame.teme(),
    Frame.mod(),
    Frame.tod(),
    Frame.mod_fk5(),
    Frame.tod_fk5()
  ]

  def prepare(chief, axes, kinematics, acceleration \\ nil)

  def prepare(%StateVector{frame: frame}, _, _, _) when frame not in @inertial,
    do: {:error, :unsupported_reference_frame}

  def prepare(%StateVector{position_km: r, velocity_km_s: v} = chief, axes, kinematics, a)
      when axes in [:ric, :rtn, :lvlh, :vnc, :tnw] and kinematics in [:inertial, :rotating] do
    h = V.cross(r, v)
    first = if axes in [:vnc, :tnw], do: v, else: r

    with {:ok, u} <- unit(first),
         {:ok, n} <- unit(h),
         {:ok, rate} <- angular_velocity(kinematics, axes, a, r, v, first, h, u, n) do
      transverse = V.cross(n, u)

      matrix =
        case axes do
          axis when axis in [:rtn, :ric, :tnw] -> {u, transverse, n}
          :lvlh -> {transverse, V.scale(n, -1), V.scale(u, -1)}
          :vnc -> {u, n, V.scale(transverse, -1)}
        end

      {:ok, %__MODULE__{chief: chief, matrix: matrix, omega: Matrix.rotate(matrix, rate)}}
    end
  end

  def prepare(_, _, _, _), do: {:error, :invalid_local_frame}

  defp unit(vector) do
    case V.norm(vector) do
      n when n > 0 -> {:ok, V.scale(vector, 1 / n)}
      _ -> {:error, :degenerate_orbit}
    end
  end

  defp angular_velocity(:inertial, _, _, _, _, _, _, _, _), do: {:ok, {0, 0, 0}}

  defp angular_velocity(:rotating, axes, a, r, v, first, h, u, n) do
    if V.valid?(a) do
      # For the triad (u, n×u, n), u×u' supplies spin perpendicular to u.
      # The remaining component along u is (n×n')·u. Parallel derivatives drop out.
      derivative = if axes in [:vnc, :tnw], do: a, else: v
      turn = V.scale(V.cross(u, derivative), 1 / V.norm(first))
      plane_rate = V.dot(V.cross(n, V.cross(r, a)), u) / V.norm(h)
      {:ok, V.add(turn, V.scale(u, plane_rate))}
    else
      {:error, :invalid_reference_acceleration}
    end
  end

  @doc "Map chief-relative displacement and velocity (km, km/s) into local coordinates."
  def to_local(frame, dr, dv), do: Prepared.rotate(frame, dr, dv)
  def from_local(frame, r, v), do: Prepared.unapply(frame, r, v)

  @doc "Subtract the chief at its epoch and transform the deputy's relative state."
  def relative(%__MODULE__{chief: chief} = frame, %StateVector{} = deputy) do
    cond do
      chief.frame != deputy.frame ->
        {:error, :frame_mismatch}

      chief.epoch != deputy.epoch ->
        {:error, :epoch_mismatch}

      true ->
        {:ok,
         to_local(
           frame,
           V.subtract(deputy.position_km, chief.position_km),
           V.subtract(deputy.velocity_km_s, chief.velocity_km_s)
         )}
    end
  end
end
