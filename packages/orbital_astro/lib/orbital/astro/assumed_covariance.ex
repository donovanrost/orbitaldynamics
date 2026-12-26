defmodule Orbital.Astro.AssumedCovariance do
  @moduledoc """
  Empirical RTN position RMS in km by GP mean-element envelope and signed day.
  Each signed day covers the day ending at that integer away from epoch.
  Zero uses the first forward day. Both perigee and apogee must lie in the cell.
  """
  alias Orbital.Artifact.Encoding
  @external_resource Path.expand("../../../priv/gp_rtn_rms.json", __DIR__)
  @bundled JSON.decode!(File.read!(@external_resource))
  defstruct [:declaration, :digest, :cells]

  defmodule Prepared do
    @moduledoc false

    def cells(rules, digest) do
      rules["cells"]
      |> Enum.map(fn cell ->
        [lo, hi] = cell["altitude_km"]
        [emin, emax] = cell["eccentricity"]
        [imin, imax] = cell["inclination_deg"]

        bins =
          Map.new(cell["bins"], fn bin ->
            [r, t, n] = sigmas = bin["sigma_rtn_km"]

            base = %{
              model_id: rules["id"],
              model_version: rules["version"],
              model_digest: digest,
              cell: cell["id"],
              source: rules["sources"][cell["source"]],
              calibration_coverage: cell["coverage"],
              day_bin: bin["day"],
              sigma_rtn_km: sigmas,
              matrix_km2: [[r * r, 0, 0], [0, t * t, 0], [0, 0, n * n]],
              age_basis: :element_epoch_to_query,
              units: "km2"
            }

            evidence =
              if Map.has_key?(bin, "ci95_rtn_km") do
                Map.merge(base, %{
                  ci95_rtn_km: bin["ci95_rtn_km"],
                  n_satellites: bin["n_satellites"],
                  n_element_sets: bin["n_element_sets"],
                  n_samples: bin["n_samples"]
                })
              else
                base
              end

            {bin["day"], evidence}
          end)

        {lo, hi, emin, emax, imin, imax, bins}
      end)
      |> Enum.sort()
      |> List.to_tuple()
    end
  end

  @digest Encoding.content_digest(@bundled)
  @cells Prepared.cells(@bundled, @digest)

  def bundled,
    do: %__MODULE__{declaration: @bundled, digest: @digest, cells: @cells}

  def parse(%{"id" => id, "version" => v, "sources" => sources, "cells" => cells} = m)
      when is_integer(v) and v > 0 and is_map(sources) and is_list(cells) and cells != [] do
    if text?(id) and Enum.all?(sources, fn {k, s} -> text?(k) and text?(s) end) and
         Enum.all?(cells, &valid_cell?(&1, sources)) and
         Enum.uniq_by(cells, & &1["id"]) == cells do
      digest = Encoding.content_digest(m)
      {:ok, %__MODULE__{declaration: m, digest: digest, cells: Prepared.cells(m, digest)}}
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
      Enum.all?(bins, &valid_bin?/1) and
      Enum.map(bins, & &1["day"]) == Enum.sort(Enum.uniq(Enum.map(bins, & &1["day"])))
  end

  defp valid_cell?(_, _), do: false

  defp valid_bin?(%{"day" => day, "sigma_rtn_km" => [r, t, n]} = bin)
       when is_integer(day) and day != 0 do
    Enum.all?(
      [r, t, n],
      &(is_number(&1) and &1 > 0 and &1 * &1 > 0 and &1 * &1 <= 1.7976931348623157e308)
    ) and
      valid_stats?(Map.take(bin, ~w(ci95_rtn_km n_satellites n_element_sets n_samples)))
  end

  defp valid_bin?(_), do: false

  defp valid_stats?(stats) when map_size(stats) == 0, do: true

  defp valid_stats?(%{
         "ci95_rtn_km" => [r, t, n],
         "n_satellites" => s,
         "n_element_sets" => e,
         "n_samples" => k
       }) do
    is_integer(s) and is_integer(e) and is_integer(k) and 0 < s and s <= e and e <= k and
      Enum.all?([r, t, n], &range?(&1, 0, 1.7976931348623157e308))
  end

  defp valid_stats?(_), do: false

  def evaluate(%__MODULE__{cells: cells}, perigee, apogee, e, i, age_days)
      when is_number(age_days) and is_number(perigee) and perigee > 0 and is_number(apogee) and
             apogee >= perigee and is_number(e) and e >= 0 and e < 1 and is_number(i) do
    case select(cells, 0, perigee, apogee, e, i, nil) do
      nil ->
        {:unsupported, :no_independent_age_calibration}

      :ambiguous ->
        {:unsupported, :ambiguous_calibration_cell}

      bins ->
        day = if age_days < 0, do: floor(age_days), else: max(1, ceil(age_days))

        case Map.fetch(bins, day) do
          {:ok, evidence} -> {:ok, Map.put(evidence, :element_age_days, age_days)}
          :error -> {:unsupported, :outside_calibrated_age}
        end
    end
  end

  def evaluate(_, _, _, _, _, _), do: {:unsupported, :no_independent_age_calibration}

  defp select(cells, index, _, _, _, _, found) when index == tuple_size(cells), do: found

  defp select(cells, index, p, a, e, i, found) do
    {lo, hi, emin, emax, imin, imax, bins} = elem(cells, index)

    cond do
      lo > p ->
        found

      hi < a or e < emin or e > emax or i < imin or i > imax ->
        select(cells, index + 1, p, a, e, i, found)

      is_nil(found) ->
        select(cells, index + 1, p, a, e, i, bins)

      true ->
        :ambiguous
    end
  end
end
