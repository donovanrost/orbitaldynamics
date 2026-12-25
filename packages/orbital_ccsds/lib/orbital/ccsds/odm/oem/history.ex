defmodule Orbital.Ccsds.Oem.History do
  @moduledoc """
  Indexed packed OEM states or covariance matrices in source order.
  Enumerate for raw native-unit rows or use zero-based `fetch/2` and `time/2`.
  """
  alias Orbital.Ccsds.{Ndm.Batch, Covariance}
  defstruct [:kind, :scale, :span, :size, count: 0, batches: {}]

  @doc false
  def new(kind, meta, reversed) do
    batches = Enum.reverse(reversed)

    size = if batches != [], do: hd(batches).count
    validate_batches!(batches, size)

    %__MODULE__{
      kind: kind,
      scale: meta["TIME_SYSTEM"],
      span: {meta["START_TIME"], meta["STOP_TIME"]},
      size: size,
      count: Enum.sum_by(batches, & &1.count),
      batches: List.to_tuple(batches)
    }
  end

  # Quotient/remainder lookup is valid only for full interior batches.
  defp validate_batches!([], nil), do: :ok
  defp validate_batches!([%{count: n}], size) when n > 0 and n <= size, do: :ok

  defp validate_batches!([%{count: size} | rest], size) when size > 0,
    do: validate_batches!(rest, size)

  defp validate_batches!(_, _), do: raise(ArgumentError, "invalid OEM batch sizes")

  def fetch(%{count: count} = h, i) when is_integer(i) and i >= 0 and i < count do
    {:ok, row(h.kind, elem(h.batches, div(i, h.size)), rem(i, h.size))}
  end

  def fetch(_, _), do: :error

  @doc "Label seconds and femtoseconds, or a conversion error for a leap or excess-precision label."
  def time(%{count: count} = h, i) when is_integer(i) and i >= 0 and i < count do
    Batch.time(elem(h.batches, div(i, h.size)), rem(i, h.size))
  end

  def time(_, _), do: :error

  @doc "Read one raw row from a :states or :covariances event batch."
  def row(:states, b, i) do
    tag = Batch.tag(b, i)

    case Batch.values(b, i) do
      <<x::float, y::float, z::float, u::float, v::float, w::float>> ->
        {tag, x, y, z, u, v, w}

      <<x::float, y::float, z::float, u::float, v::float, w::float, ax::float, ay::float,
        az::float>> ->
        {tag, x, y, z, u, v, w, ax, ay, az}
    end
  end

  def row(:covariances, b, i) do
    values = for <<x::float <- Batch.values(b, i)>>, do: x
    cov = Map.get(b.extras, i, %Covariance{})
    %{cov | epoch: Batch.tag(b, i), values: List.to_tuple(values)}
  end
end

defimpl Enumerable, for: Orbital.Ccsds.Oem.History do
  alias Orbital.Ccsds.Oem.History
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
