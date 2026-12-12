defmodule Orbital.Studies.Manifest.AtmosphereProviderInput do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider

  @provider_field "propagator_opts.atmosphere_provider"
  @supported_keys [
    "provider",
    "reference_altitude_km",
    "reference_density_kg_m3",
    "scale_height_km"
  ]

  alias Orbital.Astro.ReferenceData
  alias ReferenceData.MsisWeather

  def parse(
        %{
          "provider" => "nrlmsise00",
          "constant_indices" => %{"f107" => f, "f107a" => c, "ap" => ap} = indices
        } = spec,
        _
      )
      when map_size(spec) == 2 and map_size(indices) == 3 do
    with {:ok, w} <- MsisWeather.constant(f, c, if(is_list(ap), do: List.to_tuple(ap), else: ap)),
         do: empirical(w)
  end

  def parse(
        %{
          "provider" => "nrlmsise00",
          "space_weather" => %{"path" => path, "sha256" => sha} = input
        } = spec,
        base
      )
      when map_size(spec) == 2 and is_binary(path) and byte_size(path) > 0 do
    with true <- Map.keys(input) -- ~w(path sha256 retrieved_at) == [],
         {:ok, retrieved} <- retrieved_at(input["retrieved_at"]),
         {:ok, data} <-
           ReferenceData.ingest_file(
             :celestrak_sw_csv,
             Path.expand(path, base),
             %{"sha256" => sha},
             source: "CelesTrak",
             retrieved_at: retrieved
           ),
         {:ok, w} <- MsisWeather.prepare(data) do
      empirical(w)
    else
      false -> {:error, {:invalid_field, @provider_field}}
      error -> error
    end
  end

  def parse(spec, _), do: parse(spec)
  defp empirical(w), do: {:ok, {Orbital.Astro.Environment.NRLMSISE00, [weather: w]}}
  defp retrieved_at(nil), do: {:ok, nil}

  defp retrieved_at(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, t, _} -> {:ok, t}
      _ -> {:error, {:invalid_field, "space_weather.retrieved_at"}}
    end
  end

  defp retrieved_at(_), do: {:error, {:invalid_field, "space_weather.retrieved_at"}}

  def parse(nil), do: {:ok, nil}
  def parse("exponential_reference"), do: {:ok, ExponentialAtmosphereProvider}

  def parse(%{} = spec) do
    with :ok <- validate_keys(spec),
         :ok <- validate_provider(spec),
         {:ok, reference_altitude_km} <- optional_number(spec, "reference_altitude_km"),
         {:ok, reference_density_kg_m3} <-
           optional_non_negative_number(spec, "reference_density_kg_m3"),
         {:ok, scale_height_km} <- optional_positive_number(spec, "scale_height_km") do
      opts =
        []
        |> Encoding.maybe_put(:reference_altitude_km, reference_altitude_km)
        |> Encoding.maybe_put(:reference_density_kg_m3, reference_density_kg_m3)
        |> Encoding.maybe_put(:scale_height_km, scale_height_km)

      if opts == [] do
        {:ok, ExponentialAtmosphereProvider}
      else
        {:ok, {ExponentialAtmosphereProvider, opts}}
      end
    end
  end

  def parse(_spec), do: {:error, {:invalid_field, @provider_field}}

  defp validate_keys(spec) do
    case spec |> Map.keys() |> Enum.sort() |> Enum.find(&(&1 not in @supported_keys)) do
      nil -> :ok
      key -> {:error, {:unsupported_option, @provider_field, key}}
    end
  end

  defp validate_provider(%{"provider" => "exponential_reference"}), do: :ok

  defp validate_provider(%{"provider" => _provider}),
    do: {:error, {:invalid_field, "#{@provider_field}.provider"}}

  defp validate_provider(_spec), do: {:error, {:missing_field, "#{@provider_field}.provider"}}

  defp optional_number(spec, key) do
    case Map.fetch(spec, key) do
      {:ok, value} when is_number(value) -> {:ok, value * 1.0}
      {:ok, nil} -> {:ok, nil}
      {:ok, _value} -> {:error, {:invalid_field, "#{@provider_field}.#{key}"}}
      :error -> {:ok, nil}
    end
  end

  defp optional_non_negative_number(spec, key) do
    with {:ok, value} <- optional_number(spec, key) do
      if is_nil(value) or value >= 0.0,
        do: {:ok, value},
        else: {:error, {:invalid_field, "#{@provider_field}.#{key}"}}
    end
  end

  defp optional_positive_number(spec, key) do
    with {:ok, value} <- optional_number(spec, key) do
      if is_nil(value) or value > 0.0,
        do: {:ok, value},
        else: {:error, {:invalid_field, "#{@provider_field}.#{key}"}}
    end
  end
end
