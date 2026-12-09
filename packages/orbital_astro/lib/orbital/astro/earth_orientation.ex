defmodule Orbital.Astro.EarthOrientation do
  @moduledoc """
  IERS 2010 CIO-based Earth orientation. Prepare a rotation for an epoch and
  reuse it for many states. Forward maps celestial coordinates to terrestrial
  coordinates. Velocity uses the LOD-adjusted spin in TIRS.
  """
  alias Orbital.Astro.EarthOrientation.{CIPTable, Matrix, Model, Parameters}
  alias Orbital.Foundation.{Epoch, Vector3}
  @spin 7.292115146706979e-5
  @bias Model.bias()
  @enforce_keys [:to_tirs, :from_tirs, :rate, :tt, :ut1]
  defstruct @enforce_keys

  def spin(%Parameters{} = eop), do: @spin * (1 - eop.supplied.lod_s / 86400)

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
        :caller_supplied_eop,
        :no_pole_rates_in_velocity,
        :no_subdaily_eop_corrections
      ]
    }
  end

  @doc "Compute GCRF → ITRF orientation, optionally using a nominal CIP table."
  def rotation(epoch, eop, source \\ :exact)

  def rotation(%Epoch{} = epoch, %Parameters{} = eop, source) do
    opts = [ut1_utc: eop.supplied.ut1_utc_s]

    with {:ok, tt} <- Epoch.convert(epoch, :tt, opts),
         {:ok, ut1} <- Epoch.convert(epoch, :ut1, opts),
         {:ok, {x, y, s}} <- cip(source, tt.seconds_since_j2000) do
      x = x + eop.dx_rad
      y = y + eop.dy_rad

      if x * x + y * y < 1 do
        q = Model.celestial(x, y, s)
        r = Matrix.rz(rotation_angle(epoch, ut1, eop.supplied.ut1_utc_s))
        w = Model.polar(eop.xp_rad, eop.yp_rad, Model.sp(Model.centuries(tt.seconds_since_j2000)))

        {:ok,
         %__MODULE__{
           to_tirs: Matrix.multiply(r, q),
           from_tirs: w,
           rate: spin(eop),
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

  def rotation(_, _, _), do: {:error, :invalid_earth_orientation_input}

  defp rotation_angle(%Epoch{scale: :utc, seconds_since_j2000: utc}, _, dut1),
    do: Model.era(utc, dut1)

  defp rotation_angle(_, ut1, _), do: Model.era(ut1.seconds_since_j2000)

  defp cip(:exact, tt), do: {:ok, Model.xys(tt)}
  defp cip(%CIPTable{} = table, tt), do: CIPTable.lookup(table, tt)
  defp cip(_, _), do: {:error, {:invalid_input, :cip_source}}

  @doc "Compose the fixed EME2000 → GCRF bias before the celestial rotation."
  def from_eme2000(rotation),
    do: %{rotation | to_tirs: Matrix.multiply(rotation.to_tirs, Matrix.transpose(@bias))}

  @doc "Fixed GCRF → EME2000 rotation, independent of time and EOP."
  def frame_bias do
    %__MODULE__{
      to_tirs: @bias,
      from_tirs: {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}},
      rate: 0.0,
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
    p = Matrix.rotate(rotation.to_tirs, position)

    v =
      Vector3.subtract(
        Matrix.rotate(rotation.to_tirs, velocity),
        Vector3.cross({0, 0, rotation.rate}, p)
      )

    {Matrix.rotate(rotation.from_tirs, p), Matrix.rotate(rotation.from_tirs, v)}
  end

  def state(rotation, position, velocity, :inverse) do
    wt = Matrix.transpose(rotation.from_tirs)
    p = Matrix.rotate(wt, position)
    v = Vector3.add(Matrix.rotate(wt, velocity), Vector3.cross({0, 0, rotation.rate}, p))
    rt = Matrix.transpose(rotation.to_tirs)
    {Matrix.rotate(rt, p), Matrix.rotate(rt, v)}
  end
end
