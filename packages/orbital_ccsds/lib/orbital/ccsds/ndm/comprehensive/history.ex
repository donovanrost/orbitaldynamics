defmodule Orbital.Ccsds.Ndm.Comprehensive.Block do
  @moduledoc "Section fields, leading comments and, for a history, enumerable native-unit rows."
  defstruct [:kind, fields: %{}, comments: [], rows: [], children: []]
end

defmodule Orbital.Ccsds.Ndm.Comprehensive.History do
  @moduledoc "Packed numeric batches. Enumerate to obtain tuples with the epoch first."
  alias Orbital.Ccsds.Ndm.Batch
  defstruct batches: {}, count: 0, size: nil

  @doc false
  def new(reversed, count) do
    batches = Enum.reverse(reversed)
    %__MODULE__{count: count, batches: List.to_tuple(batches), size: size(hd(batches))}
  end

  defp size(%Batch{count: n}), do: n
  defp size({width, data}), do: div(byte_size(data), width)

  def fetch(%{count: n, size: size, batches: batches}, i) when is_integer(i) and i >= 0 and i < n,
    do: {:ok, row(elem(batches, div(i, size)), rem(i, size))}

  def fetch(_, _), do: :error
  @doc "Relative seconds, or absolute civil seconds and femtoseconds as in OEM."
  def time(%{count: n, size: size, batches: batches}, i)
      when is_integer(i) and i >= 0 and i < n do
    j = rem(i, size)

    case elem(batches, div(i, size)) do
      %Batch{} = b ->
        Batch.time(b, j)

      {stride, data} ->
        <<_::binary-size(^j * ^stride), t::float, _::binary>> = data
        {:ok, t}
    end
  end

  def time(_, _), do: :error

  defp row(%Batch{} = b, i) do
    values = for <<x::float <- Batch.values(b, i)>>, do: x
    List.to_tuple([Batch.tag(b, i) | values])
  end

  defp row({stride, data}, i), do: tuple(binary_part(data, i * stride, stride))
  defp tuple(data), do: List.to_tuple(for <<x::float <- data>>, do: x)
  @doc false
  def pack([{row, {_, _, _}} | _] = rows) when is_tuple(row) do
    data =
      Enum.map(rows, fn {r, order} ->
        [tag | values] = Tuple.to_list(r)
        {tag, order, values}
      end)

    Batch.pack(data, length(rows), (tuple_size(row) - 1) * 8, false, %{})
  end

  def pack([row | _] = rows) do
    {tuple_size(row) * 8, pack_rows(rows, 0, <<>>)}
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
    Enum.map_reduce(Tuple.to_list(batches), acc, fn batch, a ->
      Enum.map_reduce(unpack(batch), a, fun)
    end)
  end

  def map_batches(rows, acc, fun), do: Enum.map_reduce(rows, acc, fun)

  defp unpack({56, data}) do
    for <<t::float, x::float, y::float, z::float, vx::float, vy::float, vz::float <- data>>,
      do: {t, x, y, z, vx, vy, vz}
  end

  defp unpack({64, data}) do
    for <<t::float, a::float, b::float, c::float, d::float, e::float, f::float,
          g::float <- data>>,
        do: {t, a, b, c, d, e, f, g}
  end

  defp unpack({stride, data}), do: for(<<chunk::binary-size(^stride) <- data>>, do: tuple(chunk))

  defp unpack(%Batch{stride: 48, data: data} = batch) do
    for <<x::float, y::float, z::float, u::float, v::float, w::float <- data>>, reduce: {0, []} do
      {i, rows} -> {i + 1, [{Batch.tag(batch, i), x, y, z, u, v, w} | rows]}
    end
    |> elem(1)
    |> Enum.reverse()
  end

  defp unpack(%Batch{count: n} = b), do: for(i <- 0..(n - 1), do: row(b, i))
end

defimpl Enumerable, for: Orbital.Ccsds.Ndm.Comprehensive.History do
  alias Orbital.Ccsds.Ndm.Comprehensive.History
  def count(h), do: {:ok, h.count}
  def member?(_, _), do: {:error, __MODULE__}

  def slice(h),
    do:
      {:ok, h.count,
       fn start, len, step ->
         Enum.map(0..(len - 1)//1, fn i ->
           {:ok, row} = History.fetch(h, start + i * step)
           row
         end)
       end}

  def reduce(h, acc, fun),
    do:
      Enumerable.reduce(0..(h.count - 1)//1, acc, fn i, a ->
        {:ok, row} = History.fetch(h, i)
        fun.(row, a)
      end)
end
