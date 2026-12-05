defmodule C7.PrettyJson do
  @moduledoc false
  # Deterministic pretty printer: sorted object keys, two-space indent, short scalar arrays inline.
  def encode(term), do: do_encode(term, 0) <> "\n"

  defp do_encode(map, indent) when is_map(map) and not is_struct(map) do
    if map_size(map) == 0 do
      "{}"
    else
      pad = String.duplicate("  ", indent + 1)

      body =
        map
        |> Enum.sort_by(fn {k, _} -> to_string(k) end)
        |> Enum.map_join(",\n", fn {k, v} ->
          pad <> JSON.encode!(to_string(k)) <> ": " <> do_encode(v, indent + 1)
        end)

      "{\n" <> body <> "\n" <> String.duplicate("  ", indent) <> "}"
    end
  end

  defp do_encode([], _indent), do: "[]"

  defp do_encode(list, indent) when is_list(list) do
    if Enum.all?(list, &scalar?/1) and length(list) <= 8 and
         byte_size(JSON.encode!(list)) <= 100 do
      JSON.encode!(list)
    else
      pad = String.duplicate("  ", indent + 1)

      body = Enum.map_join(list, ",\n", fn v -> pad <> do_encode(v, indent + 1) end)
      "[\n" <> body <> "\n" <> String.duplicate("  ", indent) <> "]"
    end
  end

  defp do_encode(value, _indent), do: JSON.encode!(value)

  defp scalar?(v), do: not (is_map(v) or is_list(v))
end
