defmodule Orbital.OrbitData.Catalog.Index do
  @moduledoc false
  import Bitwise

  # Keep the sort keys immediate on a 64-bit VM. Sorting by row within a hash
  # also gives source order for shared aliases, even with unrelated collisions.
  @bits 27
  @mask 0xFFFFFFFF
  def key(id, row) when row <= @mask, do: hash(id) <<< 32 ||| row
  defp hash(id), do: :erlang.phash2(id, 1 <<< @bits)
  defp bit_width(0), do: 0
  defp bit_width(n), do: 1 + bit_width(n >>> 1)

  def build(keys, read) do
    shift = max(0, @bits - max(0, bit_width(length(keys)) - 2))
    sorted = Enum.sort(keys)
    data = for key <- sorted, into: <<>>, do: <<key::64>>
    offsets = directory(data, shift, 0, 0, <<0::32>>, 1 <<< (@bits - shift))
    {{shift, offsets, data}, collisions(sorted, read, [])}
  end

  # Prefix offsets delimit short contiguous buckets. Empty buckets repeat
  # the next offset. The sentinel makes the last bucket ordinary.
  defp directory(_, _, bucket, _offset, acc, bucket), do: acc

  defp directory(<<h::32, _::32, rest::binary>>, shift, bucket, offset, acc, n)
       when h >>> shift == bucket,
       do: directory(rest, shift, bucket, offset + 1, acc, n)

  defp directory(data, shift, bucket, offset, acc, n),
    do: directory(data, shift, bucket + 1, offset, <<acc::binary, offset::32>>, n)

  defp collisions([a, b | _] = keys, read, acc) when a >>> 32 == b >>> 32 do
    {run, rest} = Enum.split_while(keys, &(&1 >>> 32 == a >>> 32))
    groups = Enum.group_by(run, &read.(&1 &&& @mask), &(&1 &&& @mask))

    collisions(
      rest,
      read,
      Enum.reduce(groups, acc, fn
        {_, [_]}, acc -> acc
        pair, acc -> [pair | acc]
      end)
    )
  end

  defp collisions([_ | rest], read, acc), do: collisions(rest, read, acc)
  defp collisions([], _, acc), do: acc

  def lookup({shift, offsets, data}, id, read) do
    h = hash(id)
    pos = (h >>> shift) * 4
    <<_::binary-size(^pos), first::32, last::32, _::binary>> = offsets

    for <<^h::32, row::32 <- binary_part(data, first * 8, (last - first) * 8)>>,
        read.(row) === id, do: row
  end
end
