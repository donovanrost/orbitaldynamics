defmodule Orbital.Astro.EarthOrientation.Parameters do
  @moduledoc """
  Earth orientation at a single instant. Construct from a map in publication
  units. Supply excess length of day in seconds, polar motion in arcseconds,
  celestial pole offsets in milliarcseconds and signed UT1 minus UTC in seconds.
  """
  @fields [:ut1_utc_s, :xp_arcsec, :yp_arcsec, :dx_mas, :dy_mas, :lod_s]
  @enforce_keys [:supplied, :xp_rad, :yp_rad, :dx_rad, :dy_rad]
  defstruct @enforce_keys ++ [:leap_seconds]

  def time_options(%__MODULE__{supplied: p, leap_seconds: nil}), do: [ut1_utc: p.ut1_utc_s]

  def time_options(%__MODULE__{supplied: p, leap_seconds: h}),
    do: [ut1_utc: p.ut1_utc_s, leap_seconds: h]

  @as2r :math.pi() / 648_000
  def new(
        %{ut1_utc_s: dut1, xp_arcsec: xp, yp_arcsec: yp, dx_mas: dx, dy_mas: dy, lod_s: lod} =
          inputs
      )
      when map_size(inputs) == 6 and is_number(dut1) and abs(dut1) < 0.9 and is_number(xp) and
             is_number(yp) and is_number(dx) and is_number(dy) and is_number(lod) do
    {:ok,
     %__MODULE__{
       supplied: inputs,
       xp_rad: xp * @as2r,
       yp_rad: yp * @as2r,
       dx_rad: dx * (@as2r / 1000),
       dy_rad: dy * (@as2r / 1000)
     }}
  rescue
    ArithmeticError -> {:error, :invalid_earth_orientation_parameters}
  end

  def new(_), do: {:error, :invalid_earth_orientation_parameters}

  def fields, do: @fields
end
