defmodule Orbital.Studies.Manifest.EarthOrientationInput do
  @moduledoc false

  def leaps(nil, _), do: {:ok, []}

  def leaps(%{"path" => path, "sha256" => sha, "format" => name} = input, base)
      when is_binary(path) and path != "" do
    with [] <- Map.keys(input) -- ~w(path sha256 format retrieved_on),
         {:ok, format} <-
           Map.fetch(
             %{"leap_second_dat" => :leap_second_dat, "leap_seconds_list" => :leap_seconds_list},
             name
           ),
         {:ok, retrieved} <- date(input["retrieved_on"]),
         {:ok, raw} <-
           Orbital.Astro.ReferenceData.ingest_file(
             format,
             Path.expand(path, base),
             %{"sha256" => sha},
             source: "Leap-second publication",
             retrieved_on: retrieved
           ),
         {:ok, h} <- Orbital.Astro.ReferenceData.pin_leap_seconds(raw, sha) do
      {:ok, [leap_seconds: h]}
    else
      {:error, _} = err -> err
      _ -> {:error, {:invalid_field, "leap_seconds"}}
    end
  end

  def leaps(_, _), do: {:error, {:invalid_field, "leap_seconds"}}

  def parse(input, base, leaps \\ nil)
  def parse(nil, _, _), do: {:ok, []}

  def parse(%{"path" => path, "sha256" => sha} = input, base, leaps)
      when is_binary(path) and byte_size(path) > 0 do
    with true <-
           Map.keys(input) --
             ~w(path sha256 format subdaily column_set retrieved_on) ==
             [],
         {:ok, format} <-
           select(
             input,
             "format",
             %{"finals2000a" => :finals2000a, "eop_c04" => :eop_c04},
             "finals2000a"
           ),
         {:ok, set} <- columns(input, format),
         {:ok, components} <- Orbital.Astro.EarthOrientation.Subdaily.from_map(input),
         {:ok, retrieved} <- date(input["retrieved_on"]),
         {:ok, s} <-
           load(format, Path.expand(path, base), %{"sha256" => sha},
             leap_seconds: leaps,
             subdaily: components,
             column_set: set,
             retrieved_on: retrieved
           ) do
      {:ok, [earth_orientation: s]}
    else
      false -> {:error, {:invalid_field, "earth_orientation"}}
      error -> error
    end
  end

  def parse(_, _, _), do: {:error, {:invalid_field, "earth_orientation"}}

  defp columns(input, :eop_c04), do: select(input, "column_set", %{"c04" => :c04}, "c04")

  defp columns(input, :finals2000a),
    do:
      select(
        input,
        "column_set",
        %{"bulletin_a" => :bulletin_a, "bulletin_b" => :bulletin_b},
        "bulletin_a"
      )

  defp load(format, path, identity, opts) do
    source = if format == :eop_c04, do: "IERS EOP 20 C04", else: "IERS finals2000A"

    with {:ok, input} <-
           Orbital.Astro.ReferenceData.ingest_file(
             format,
             path,
             identity,
             Keyword.put(opts, :source, source)
           ),
         do: {:ok, input.value}
  end

  defp select(input, key, choices, default) do
    case Map.fetch(choices, Map.get(input, key, default)) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, {:invalid_field, "earth_orientation." <> key}}
    end
  end

  defp date(nil), do: {:ok, nil}
  defp date(value) when is_binary(value), do: Date.from_iso8601(value)
  defp date(_), do: {:error, :invalid_eop_date}
end
