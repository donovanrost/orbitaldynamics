defmodule Orbital.Ccsds.Ocm.Block do
  @moduledoc "Section fields, leading comments and, for a history, enumerable native-unit rows."
  defstruct [:kind, fields: %{}, comments: [], rows: []]
end

defmodule Orbital.Ccsds.Ocm.History do
  @moduledoc "Packed numeric batches. Enumerate to obtain tuples with the epoch first."
  defstruct batches: [], count: 0

  def pack([row | _] = rows) do
    start = if is_binary(elem(row, 0)), do: 1, else: 0
    width = tuple_size(row) - start
    tags = if start == 1, do: Enum.map(rows, &elem(&1, 0))

    {width * 8, tags, pack_rows(rows, start, <<>>)}
  end

  # Keep one appendable binary per batch. A nested bitstring comprehension
  # builds a separate accumulator for every tuple.
  defp pack_rows([], _, data), do: data
  defp pack_rows([row | rest], start, data), do: pack_values(row, start, rest, start, data)

  defp pack_values(row, i, rest, start, data) when i == tuple_size(row),
    do: pack_rows(rest, start, data)

  defp pack_values(row, i, rest, start, data),
    do: pack_values(row, i + 1, rest, start, <<data::binary, elem(row, i)::float>>)

  # Encoding can return nested iodata without flattening all the batches.
  def map_batches(%__MODULE__{batches: batches}, acc, fun) do
    Enum.map_reduce(batches, acc, fn batch, a -> Enum.map_reduce(unpack(batch), a, fun) end)
  end

  def map_batches(rows, acc, fun), do: Enum.map_reduce(rows, acc, fun)

  def unpack({56, nil, data}) do
    for <<t::float, x::float, y::float, z::float, vx::float, vy::float, vz::float <- data>>,
      do: {t, x, y, z, vx, vy, vz}
  end

  def unpack({stride, tags, data}) do
    rows = for <<chunk::binary-size(^stride) <- data>>, do: for(<<v::float <- chunk>>, do: v)

    if tags,
      do: Enum.zip_with(tags, rows, &List.to_tuple([&1 | &2])),
      else: Enum.map(rows, &List.to_tuple/1)
  end
end

defimpl Enumerable, for: Orbital.Ccsds.Ocm.History do
  def count(h), do: {:ok, h.count}
  def member?(_, _), do: {:error, __MODULE__}
  def slice(_), do: {:error, __MODULE__}

  def reduce(h, acc, fun),
    do:
      Enumerable.reduce(Stream.flat_map(h.batches, &Orbital.Ccsds.Ocm.History.unpack/1), acc, fun)
end
