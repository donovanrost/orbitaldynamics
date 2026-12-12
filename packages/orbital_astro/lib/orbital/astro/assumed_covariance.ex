defmodule Orbital.Astro.AssumedCovariance do
  @moduledoc """
  Empirical RTN position RMS in km by GP mean-element envelope and signed day.
  Each row [day, [R,T,N]] covers the day ending at that integer away from epoch.
  Zero uses the first forward day. Both perigee and apogee must lie in the cell.
  """
  alias Orbital.Artifact.Encoding
  @external_resource Path.expand("../../../priv/gp_rtn_rms.json", __DIR__)
  @bundled JSON.decode!(File.read!(@external_resource))
  defstruct [:declaration, :digest]

  def bundled,
    do: %__MODULE__{declaration: @bundled, digest: unquote(Encoding.content_digest(@bundled))}

  def parse(%{"id" => id, "version" => v, "sources" => sources, "cells" => cells} = m)
      when is_integer(v) and v > 0 and is_map(sources) and is_list(cells) and cells != [] do
    if text?(id) and Enum.all?(sources, fn {k, s} -> text?(k) and text?(s) end) and
         Enum.all?(cells, &valid_cell?(&1, sources)) and
         Enum.uniq_by(cells, & &1["id"]) == cells do
      {:ok, %__MODULE__{declaration: m, digest: Encoding.content_digest(m)}}
    else
      {:error, :invalid_covariance_rules}
    end
  rescue
    _ in [ArithmeticError, ArgumentError, Protocol.UndefinedError] ->
      {:error, :invalid_covariance_rules}
  end

  def parse(_), do: {:error, :invalid_covariance_rules}

  defp text?(s), do: is_binary(s) and String.valid?(s) and String.trim(s) != ""

  defp range?([a, b], lo, hi),
    do: is_number(a) and is_number(b) and lo <= a and a <= b and b <= hi

  defp range?(_, _, _), do: false

  defp valid_cell?(c, sources) when is_map(c) do
    bins = c["bins"]

    text?(c["id"]) and text?(c["coverage"]) and Map.has_key?(sources, c["source"]) and
      range?(c["altitude_km"], 0, 1.0e12) and range?(c["inclination_deg"], 0, 180) and
      range?(c["eccentricity"], 0, 1) and is_list(bins) and bins != [] and
      Enum.all?(bins, fn
        [day, [r, t, n]] ->
          is_integer(day) and day != 0 and
            Enum.all?(
              [r, t, n],
              &(is_number(&1) and &1 > 0 and &1 * &1 > 0 and &1 * &1 <= 1.7976931348623157e308)
            )

        _ ->
          false
      end) and Enum.map(bins, &hd/1) == Enum.sort(Enum.uniq(Enum.map(bins, &hd/1)))
  end

  defp valid_cell?(_, _), do: false

  def evaluate(%__MODULE__{declaration: rules, digest: digest}, perigee, apogee, e, i, age_days)
      when is_number(age_days) and is_number(perigee) and perigee > 0 and is_number(apogee) and
             apogee >= perigee and is_number(e) and e >= 0 and e < 1 and is_number(i) do
    cells =
      Enum.filter(rules["cells"], fn c ->
        inside?(perigee, c["altitude_km"]) and inside?(apogee, c["altitude_km"]) and
          inside?(e, c["eccentricity"]) and inside?(i, c["inclination_deg"])
      end)

    day = if age_days < 0, do: floor(age_days), else: max(1, ceil(age_days))

    case cells do
      [c] ->
        case Enum.find(c["bins"], &(hd(&1) == day)) do
          [_, [r, t, n] = sigmas] ->
            {:ok,
             %{
               model_id: rules["id"],
               model_version: rules["version"],
               model_digest: digest,
               cell: c["id"],
               source: rules["sources"][c["source"]],
               calibration_coverage: c["coverage"],
               day_bin: day,
               sigma_rtn_km: sigmas,
               matrix_km2: [[r * r, 0, 0], [0, t * t, 0], [0, 0, n * n]],
               element_age_days: age_days,
               age_basis: :element_epoch_to_query,
               units: "km2"
             }}

          nil ->
            {:unsupported, :outside_calibrated_age}
        end

      [] ->
        {:unsupported, :no_independent_age_calibration}

      _ ->
        {:unsupported, :ambiguous_calibration_cell}
    end
  end

  def evaluate(_, _, _, _, _, _), do: {:unsupported, :no_independent_age_calibration}
  defp inside?(v, [a, b]), do: v >= a and v <= b
end
