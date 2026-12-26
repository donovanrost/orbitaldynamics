defmodule Orbital.Astro.EarthOrientation do
  @moduledoc """
  IERS 2010 CIO-based Earth orientation. Prepare a rotation for an epoch and
  reuse it for many states. Forward maps celestial coordinates to terrestrial
  coordinates. Velocity includes celestial and terrestrial pole motion and the instantaneous ERA rate.
  """
  alias Orbital.Astro.EarthOrientation.{CIPTable, Matrix, Model, Native, Parameters}
  alias Orbital.Foundation.{Epoch, Vector3}
  @spin 7.292115146706979e-5
  @bias Model.bias()
  @sp_rate Model.sp(Model.centuries(1))
  @enforce_keys [:to_tirs, :from_tirs, :rate, :tt, :ut1]
  defstruct @enforce_keys ++ [:omega]

  def spin(%Parameters{} = eop), do: @spin * (1 + eop.ut1_rate)

  def capabilities do
    %{
      model: :iau_2006_2000a_cio,
      validation_level: :analysis,
      supported_time_scales: Epoch.scales(),
      supported_frame_pairs:
        for(
          a <- [:gcrf, :eci_j2000, :itrf],
          b <- [:gcrf, :eci_j2000, :itrf],
          a == :itrf != (b == :itrf),
          do: %{source: a, target: b}
        ),
      eop_fields: Parameters.fields(),
      known_limits: [
        :caller_supplied_eop
      ]
    }
  end

  @doc "Compute GCRF → ITRF orientation, optionally using a nominal CIP table."
  def rotation(epoch, eop, source \\ :exact)

  def rotation(epoch, eop, source), do: rotation(epoch, eop, source, :state)
  @doc "Position-only rotation, with no scalar spin or angular velocity."
  def position_rotation(epoch, eop, source), do: rotation(epoch, eop, source, :position)
  @doc false
  def rotation(%Epoch{} = epoch, %Parameters{} = eop, source, mode) do
    opts = Parameters.time_options(eop)

    with {:ok, tt} <- Epoch.convert(epoch, :tt, opts),
         {:ok, ut1} <- Epoch.convert(epoch, :ut1, opts),
         {:ok, {{x, y, s}, rates}} <- cip(source, Epoch.to_seconds(tt), mode) do
      x = x + eop.dx_rad
      y = y + eop.dy_rad

      if x * x + y * y < 1 do
        era = rotation_angle(epoch, ut1, eop.supplied.ut1_utc_s)
        pole = {eop.xp_rad, eop.yp_rad, Model.sp(Model.centuries(Epoch.to_seconds(tt)))}
        rate = if mode == :state, do: spin(eop)
        motion = if rate, do: {rates, eop.pole_rates, rate, @sp_rate}
        {to_tirs, from_tirs, omega} = Native.compose({x, y, s}, era, pole, motion)

        {:ok,
         %__MODULE__{
           to_tirs: to_tirs,
           from_tirs: from_tirs,
           rate: rate,
           omega: omega,
           tt: tt,
           ut1: ut1
         }}
      else
        {:error, {:invalid_input, :celestial_pole}}
      end
    end
  rescue
    ArithmeticError -> {:error, {:unsupported_state, :earth_orientation_out_of_range}}
  end

  def rotation(_, _, _, _), do: {:error, :invalid_earth_orientation_input}

  defp rotation_angle(%Epoch{scale: :utc} = utc, _, dut1),
    do: Model.era(Epoch.to_seconds(utc), dut1)

  defp rotation_angle(_, ut1, _), do: Model.era(Epoch.to_seconds(ut1))

  defp cip(:exact, tt, :state), do: {:ok, Model.xys_rates(tt)}
  defp cip(:exact, tt, :position), do: {:ok, {Model.xys(tt), nil}}
  defp cip(%CIPTable{} = table, tt, :state), do: CIPTable.lookup_rates(table, tt)

  defp cip(%CIPTable{} = table, tt, :position) do
    with {:ok, v} <- CIPTable.lookup(table, tt), do: {:ok, {v, nil}}
  end

  defp cip(_, _, _), do: {:error, {:invalid_input, :cip_source}}

  @doc "Compose the fixed EME2000 → GCRF bias before the celestial rotation."
  def from_eme2000(rotation),
    do: %{rotation | to_tirs: Matrix.multiply(rotation.to_tirs, Matrix.transpose(@bias))}

  @doc "Fixed GCRF → EME2000 rotation, independent of time and EOP."
  def frame_bias do
    %__MODULE__{
      to_tirs: @bias,
      from_tirs: {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}},
      rate: 0.0,
      omega: {0.0, 0.0, 0.0},
      tt: nil,
      ut1: nil
    }
  end

  @doc "Apply only the position rotation."
  def position(rotation, position, :forward),
    do: Matrix.rotate(rotation.from_tirs, Matrix.rotate(rotation.to_tirs, position))

  def position(rotation, position, :inverse),
    do:
      Matrix.rotate(
        Matrix.transpose(rotation.to_tirs),
        Matrix.rotate(Matrix.transpose(rotation.from_tirs), position)
      )

  @doc "Transform a position and velocity pair, in km and km/s."
  def state(rotation, position, velocity, :forward) do
    p = position(rotation, position, :forward)

    {p,
     Vector3.subtract(position(rotation, velocity, :forward), Vector3.cross(rotation.omega, p))}
  end

  def state(rotation, position, velocity, :inverse) do
    v = Vector3.add(velocity, Vector3.cross(rotation.omega, position))
    {position(rotation, position, :inverse), position(rotation, v, :inverse)}
  end
end
