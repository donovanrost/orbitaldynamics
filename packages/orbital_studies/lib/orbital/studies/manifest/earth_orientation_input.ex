defmodule Orbital.Studies.Manifest.EarthOrientationInput do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.Series

  def parse(nil, _), do: {:ok, []}

  def parse(%{"path" => path, "sha256" => sha} = input, base)
      when is_binary(path) and byte_size(path) > 0 do
    with true <-
           Map.keys(input) -- ~w(path sha256 column_set predicted retrieved_on as_of max_age_days) ==
             [],
         {:ok, set} <-
           select(
             input,
             "column_set",
             %{"bulletin_a" => :bulletin_a, "bulletin_b" => :bulletin_b},
             "bulletin_a"
           ),
         {:ok, predicted} <-
           select(input, "predicted", %{"allow" => :allow, "reject" => :reject}, "allow"),
         {:ok, retrieved} <- date(input["retrieved_on"]),
         {:ok, as_of} <- date(input["as_of"]),
         {:ok, s} <-
           Series.from_file(Path.expand(path, base), %{"sha256" => sha},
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
