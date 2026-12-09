defmodule Orbital.Studies.Manifest.EarthOrientationInput do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.Series

  def parse(nil, _), do: {:ok, []}

  def parse(%{"path" => path, "sha256" => sha} = input, base)
      when is_binary(path) and byte_size(path) > 0 do
    with true <-
           Map.keys(input) --
             ~w(path sha256 format column_set predicted retrieved_on as_of max_age_days) ==
             [],
         {:ok, format} <-
           select(
             input,
             "format",
             %{"finals2000a" => :finals2000a, "eop_c04" => :eop_c04},
             "finals2000a"
           ),
         {:ok, set} <- columns(input, format),
         {:ok, predicted} <-
           select(input, "predicted", %{"allow" => :allow, "reject" => :reject}, "allow"),
         {:ok, retrieved} <- date(input["retrieved_on"]),
         {:ok, as_of} <- date(input["as_of"]),
         {:ok, s} <-
           load(format, Path.expand(path, base), %{"sha256" => sha},
             column_set: set,
             retrieved_on: retrieved
           ),
         :ok <- age(s, as_of, input["max_age_days"]) do
      age_policy =
        if input["max_age_days"] == nil,
          do: [],
          else: [max_age_days: input["max_age_days"], as_of: as_of]

      {:ok, [earth_orientation: s, predicted: predicted] ++ age_policy}
    else
      false -> {:error, {:invalid_field, "earth_orientation"}}
      error -> error
    end
  end

  def parse(_, _), do: {:error, {:invalid_field, "earth_orientation"}}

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
  defp age(_, _, nil), do: :ok
  defp age(s, as_of, limit), do: Series.check_age(s, as_of, limit)
end
