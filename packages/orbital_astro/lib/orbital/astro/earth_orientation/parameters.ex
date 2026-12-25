defmodule Orbital.Astro.EarthOrientation.Parameters do
  @moduledoc """
  Earth orientation at a single instant. Construct from a map in publication
  units. Supply excess length of day in seconds, polar motion in arcseconds,
  celestial pole offsets in milliarcseconds and signed UT1 minus UTC in seconds.
  Provide IAU 2000A `dx_mas` and `dy_mas`, IAU 1980 `dpsi_mas` and `deps_mas`,
  or both pairs. A missing pair is distinct from an observed zero. The CIO
  model uses zero when the modern pair is absent.
  """
  @fields [:ut1_utc_s, :xp_arcsec, :yp_arcsec, :dx_mas, :dy_mas, :lod_s]
  @enforce_keys [:supplied, :xp_rad, :yp_rad, :dx_rad, :dy_rad]
  defstruct @enforce_keys ++
              [
                :leap_seconds,
                :ut1_tai,
                :ut1_rate,
                :fk5,
                :pole_product,
                pole_rates: {0.0, 0.0, 0.0, 0.0},
                subdaily: []
              ]

  def time_options(%__MODULE__{ut1_tai: offset, leap_seconds: nil}) when not is_nil(offset),
    do: [ut1_tai: offset]

  def time_options(%__MODULE__{ut1_tai: offset, leap_seconds: h}) when not is_nil(offset),
    do: [ut1_tai: offset, leap_seconds: h]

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
       ut1_rate: -lod / 86400,
       xp_rad: xp * @as2r,
       yp_rad: yp * @as2r,
       dx_rad: dx * (@as2r / 1000),
       dy_rad: dy * (@as2r / 1000)
     }}
  rescue
    ArithmeticError -> {:error, :invalid_earth_orientation_parameters}
  end

  def new(%{dpsi_mas: psi, deps_mas: eps} = inputs) when is_number(psi) and is_number(eps) do
    with {:ok, p} <-
           inputs
           |> Map.drop([:dpsi_mas, :deps_mas])
           |> Map.put_new(:dx_mas, 0.0)
           |> Map.put_new(:dy_mas, 0.0)
           |> new(),
         true <- Map.has_key?(inputs, :dx_mas) == Map.has_key?(inputs, :dy_mas) do
      {:ok,
       %{
         p
         | supplied: inputs,
           fk5: {psi * (@as2r / 1000), eps * (@as2r / 1000), 0.0, 0.0},
           pole_product: :supplied
       }}
    else
      _ -> {:error, :invalid_earth_orientation_parameters}
    end
  rescue
    ArithmeticError -> {:error, :invalid_earth_orientation_parameters}
  end

  def new(_), do: {:error, :invalid_earth_orientation_parameters}

  @doc "Supply optional instantaneous pole rates in radians per second."
  def new(%{dpsi_mas: _, deps_mas: _} = inputs, rates) when is_map(rates) do
    {fk, rest} = Map.split(rates, [:dpsi_rad_s, :deps_rad_s])

    with true <- Enum.all?(Map.values(fk), &is_number/1),
         true <-
           Map.has_key?(inputs, :dx_mas) or
             not (Map.has_key?(rest, :dx_rad_s) or Map.has_key?(rest, :dy_rad_s)),
         {:ok, p} <- with_rates(inputs, rest) do
      {a, b, _, _} = p.fk5
      {:ok, %{p | fk5: {a, b, Map.get(fk, :dpsi_rad_s, 0.0), Map.get(fk, :deps_rad_s, 0.0)}}}
    else
      _ -> {:error, :invalid_earth_orientation_parameters}
    end
  end

  def new(inputs, rates) when is_map(rates), do: with_rates(inputs, rates)
  def new(_, _), do: {:error, :invalid_earth_orientation_parameters}

  defp with_rates(inputs, rates) do
    fields = [:xp_rad_s, :yp_rad_s, :dx_rad_s, :dy_rad_s]

    with {:ok, p} <- new(inputs),
         true <- Map.keys(rates) -- fields == [] and Enum.all?(Map.values(rates), &is_number/1) do
      {:ok, %{p | pole_rates: List.to_tuple(Enum.map(fields, &Map.get(rates, &1, 0.0)))}}
    else
      _ -> {:error, :invalid_earth_orientation_parameters}
    end
  end

  def rates(%__MODULE__{fk5: {_, _, dp, de}} = p) do
    r = rates(%{p | fk5: nil})
    Map.merge(r, %{dpsi_rad_s: dp, deps_rad_s: de})
  end

  def rates(%__MODULE__{supplied: supplied, pole_rates: {x, y, _, _}, ut1_rate: u})
      when not is_map_key(supplied, :dx_mas) do
    %{xp_rad_s: x, yp_rad_s: y, ut1_tai_s_s: u, effective_lod_s: -86400 * u}
  end

  def rates(%__MODULE__{pole_rates: {x, y, dx, dy}, ut1_rate: u}) do
    %{
      xp_rad_s: x,
      yp_rad_s: y,
      dx_rad_s: dx,
      dy_rad_s: dy,
      ut1_tai_s_s: u,
      effective_lod_s: -86400 * u
    }
  end

  def fields, do: @fields
end
