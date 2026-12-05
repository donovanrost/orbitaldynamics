defmodule OrbitalOracle.Canonical do
  @moduledoc "Canonical JSON: map keys sorted, pretty printed, one value per line, trailing newline."

  @doc "Encodes a decoded JSON term canonically."
  def encode(term), do: IO.iodata_to_binary([encode_value(term, 0), "\n"])

  defp encode_value(map, depth) when is_map(map) and map_size(map) > 0 do
    pad = String.duplicate("  ", depth + 1)

    body =
      map
      |> Enum.sort_by(fn {k, _} -> to_string(k) end)
      |> Enum.map_join(",\n", fn {k, v} ->
        pad <> scalar(to_string(k)) <> ": " <> encode_value(v, depth + 1)
      end)

    "{\n" <> body <> "\n" <> String.duplicate("  ", depth) <> "}"
  end

  defp encode_value(list, depth) when is_list(list) and list != [] do
    pad = String.duplicate("  ", depth + 1)
    body = Enum.map_join(list, ",\n", &(pad <> encode_value(&1, depth + 1)))
    "[\n" <> body <> "\n" <> String.duplicate("  ", depth) <> "]"
  end

  defp encode_value(value, _depth), do: scalar(value)

  defp scalar(value), do: IO.iodata_to_binary(:json.encode(value))
end
