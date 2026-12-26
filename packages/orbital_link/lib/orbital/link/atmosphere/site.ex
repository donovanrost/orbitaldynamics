defmodule Orbital.Link.Atmosphere.Site do
  @moduledoc """
  Annual site climatology from a caller-supplied JSON snapshot. Numeric fields inherit
  the site's source and version. A field may override either with an object containing
  `value`, `source` and/or `version`. Units are explicit in field names.
  """
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Link.Atmosphere.Troposphere

  defstruct [
    :latitude,
    :height_difference,
    :rain_rate,
    :nwet,
    :gas_route,
    :gas_percent,
    :cloud_percent,
    :liquid,
    :mean,
    :surface,
    :column,
    :tmr,
    :tmr_source,
    :dataset
  ]

  @numeric ~w(latitude_deg station_height_km rain_rate_001_mm_h rain_height_km isotherm_0c_height_km median_nwet humidity_percent humidity_temperature_c cloud_percent cloud_liquid_kg_m2 mean_pressure_hpa mean_temperature_k mean_vapour_g_m3 gas_percent pressure_hpa temperature_k vapour_g_m3 integrated_vapour_kg_m2 sky_surface_temperature_k)
  def parse(bytes) when is_binary(bytes) do
    with {:ok, fields} when is_map(fields) <- JSON.decode(bytes) do
      source = text!(fields["source"])
      version = text!(fields["version"])
      true = Map.keys(fields) -- (@numeric ++ ~w(source version gas_route)) == []

      {numbers, overrides} =
        Enum.reduce(Map.take(fields, @numeric), {%{}, %{}}, fn {key, raw}, {values, refs} ->
          case raw do
            %{"value" => value} = spec ->
              true = Map.keys(spec) -- ~w(value source version) == []

              ref = %{
                "source" => text!(Map.get(spec, "source", source)),
                "version" => text!(Map.get(spec, "version", version))
              }

              {Map.put(values, key, number!(value)), Map.put(refs, key, ref)}

            value ->
              {Map.put(values, key, number!(value)), refs}
          end
        end)

      dataset =
        Dataset.new!(%{
          "kind" => "itu.site",
          "source" => source,
          "version" => version,
          "sha256" => Encoding.sha256_hex(bytes),
          "byte_count" => byte_size(bytes),
          "provenance" => %{"field_overrides" => overrides}
        })

      {:ok, build(numbers, fields["gas_route"], dataset)}
    else
      _ -> {:error, :invalid_site}
    end
  rescue
    _ in [ArgumentError, MatchError, KeyError, FunctionClauseError, ArithmeticError] ->
      {:error, :invalid_site}
  end

  def parse(_), do: {:error, :invalid_site}

  defp build(n, route, dataset) do
    height =
      case Map.take(n, ~w(rain_height_km isotherm_0c_height_km)) |> Map.to_list() do
        [{"rain_height_km", h}] -> h
        [{"isotherm_0c_height_km", h}] -> h + 0.36
        _ -> raise ArgumentError
      end

    mean = surface!(n, "mean_")

    nwet =
      case Map.take(n, ~w(median_nwet humidity_percent humidity_temperature_c)) do
        %{"median_nwet" => v} = m when map_size(m) == 1 and v >= 0 ->
          v

        %{"humidity_percent" => h, "humidity_temperature_c" => t} = m when map_size(m) == 2 ->
          {:ok, v} = Troposphere.wet_refractivity(t, h, elem(mean, 0))
          v

        _ ->
          raise ArgumentError
      end

    {gas_percent, surface} =
      case route do
        "at_probability" ->
          {percent!(n, "gas_percent"), surface!(n, "")}

        "mean" ->
          true = Map.take(n, ~w(gas_percent pressure_hpa temperature_k vapour_g_m3)) == %{}
          {nil, mean}

        _ ->
          raise ArgumentError
      end

    site = %__MODULE__{
      latitude: Map.fetch!(n, "latitude_deg"),
      height_difference: height - Map.fetch!(n, "station_height_km"),
      rain_rate: positive_or_zero!(n, "rain_rate_001_mm_h"),
      nwet: nwet,
      gas_route: route,
      gas_percent: gas_percent,
      cloud_percent: percent!(n, "cloud_percent"),
      liquid: positive_or_zero!(n, "cloud_liquid_kg_m2"),
      mean: mean,
      surface: surface,
      column: positive_or_zero!(n, "integrated_vapour_kg_m2"),
      dataset: dataset
    }

    finish(site, n["sky_surface_temperature_k"])
  end

  @doc false
  def finish(%__MODULE__{} = site, sky) do
    true = abs(site.latitude) <= 90
    check_surface(site.mean)
    check_surface(site.surface)

    case sky do
      nil ->
        %{site | tmr: 275.0, tmr_source: "default_275_k"}

      t when is_number(t) and t > 0 ->
        %{site | tmr: 37.34 + 0.81 * t, tmr_source: "surface_temperature"}

      _ ->
        raise ArgumentError
    end
  end

  defp check_surface({p, t, rho}) do
    true = t > 0 and p > rho * t / 216.7
  end

  defp surface!(n, prefix) do
    p = Map.fetch!(n, prefix <> "pressure_hpa")
    t = Map.fetch!(n, prefix <> "temperature_k")
    rho = positive_or_zero!(n, prefix <> "vapour_g_m3")
    {p, t, rho}
  end

  defp percent!(n, key) do
    p = Map.fetch!(n, key)
    true = p > 0 and p <= 100
    p
  end

  defp positive_or_zero!(n, key) do
    v = Map.fetch!(n, key)
    true = v >= 0
    v
  end

  defp number!(n) when is_number(n), do: n * 1.0

  defp text!(s) when is_binary(s) do
    true = String.trim(s) != ""
    s
  end
end
