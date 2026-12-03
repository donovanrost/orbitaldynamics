defmodule RefinedFleetDigest do
  @moduledoc false

  # Feed exactly the same bytes as term_to_binary(report, [:deterministic]).
  # The top three map levels reach the horizon and resource asset tables.
  # Bound each final binary to a group of at most 16 entries.
  def physics(report) do
    :crypto.hash_init(:sha256)
    |> :crypto.hash_update(<<131>>)
    |> update(report, 3)
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  end

  defp update(hash, map, depth) when is_map(map) and depth > 0 do
    keys = Map.keys(map)

    if Enum.all?(keys, &is_binary/1) do
      header = <<116, map_size(map)::unsigned-big-32>>

      hash = :crypto.hash_update(hash, header)
      keys = Enum.sort(keys)

      if depth == 1 do
        # Reuse OTP's map encoder for contiguous key ranges. Strip the partial
        # map header since the complete map header was already fed above.
        keys
        |> Enum.chunk_every(16)
        |> Enum.reduce(hash, fn batch, acc ->
          <<131, 116, _size::32, entries::binary>> =
            :erlang.term_to_binary(Map.take(map, batch), [:deterministic])

          :crypto.hash_update(acc, entries)
        end)
      else
        Enum.reduce(keys, hash, fn key, acc ->
          acc |> append_term(key) |> update(Map.fetch!(map, key), depth - 1)
        end)
      end
    else
      append_term(hash, map)
    end
  end

  defp update(hash, term, _depth), do: append_term(hash, term)

  defp append_term(hash, term) do
    <<131, body::binary>> = :erlang.term_to_binary(term, [:deterministic])
    :crypto.hash_update(hash, body)
  end
end
