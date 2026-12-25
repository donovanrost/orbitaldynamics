defmodule Orbital.Ccsds.Ndm.Batch do
  @moduledoc """
  Packed rows with original calendar labels. Times are civil label counts,
  before any conversion to a continuous scale. Use the history accessors to
  read individual rows.
  """
  alias Orbital.Foundation.CalendarTime
  defstruct [:count, :stride, :tags, :offsets, :times, :data, :presence, :extras]

  @doc false
  def pack(rows, count, stride, mixed, extras) do
    pack(rows, stride, mixed, <<>>, <<0::32>>, <<>>, <<>>, <<>>, count, extras)
  end

  defp pack([], stride, _, tags, offsets, times, data, flags, count, extras) do
    %__MODULE__{
      count: count,
      stride: stride,
      tags: tags,
      offsets: offsets,
      times: times,
      data: data,
      presence: flags,
      extras: extras
    }
  end

  defp pack(
         [{tag, {s, ordinary, digits}, values} | rest],
         stride,
         mixed,
         tags,
         offsets,
         times,
         data,
         flags,
         count,
         extras
       ) do
    fs =
      cond do
        byte_size(digits) > 15 ->
          -2

        not ordinary ->
          -1

        true ->
          {:ok, fs} = CalendarTime.femtoseconds(digits)
          fs
      end

    n = byte_size(tags) + byte_size(tag)
    data = append(values, data)
    short = mixed and length(values) == 6
    data = if short, do: <<data::binary, 0::192>>, else: data
    flags = if mixed, do: <<flags::binary, if(short, do: 0, else: 1)>>, else: flags

    pack(
      rest,
      stride,
      mixed,
      <<tags::binary, tag::binary>>,
      <<offsets::binary, n::32>>,
      <<times::binary, s::signed-64, fs::signed-64>>,
      data,
      flags,
      count,
      extras
    )
  end

  defp append([x, y, z, u, v, w], data),
    do: <<data::binary, x::float, y::float, z::float, u::float, v::float, w::float>>

  defp append([x, y, z, u, v, w, ax, ay, az], data),
    do:
      <<data::binary, x::float, y::float, z::float, u::float, v::float, w::float, ax::float,
        ay::float, az::float>>

  defp append([], data), do: data
  defp append([x | xs], data), do: append(xs, <<data::binary, x::float>>)

  def tag(batch, i) do
    <<_::binary-size(^i * 4), a::32, b::32, _::binary>> = batch.offsets
    binary_part(batch.tags, a, b - a)
  end

  def time(batch, i) do
    <<_::binary-size(^i * 16), s::signed-64, fs::signed-64, _::binary>> = batch.times

    case fs do
      -1 -> {:error, :unrepresentable_utc_leap_second}
      -2 -> {:error, :excess_epoch_precision}
      _ -> {:ok, s, fs}
    end
  end

  def values(batch, i) do
    n = if batch.presence != "" and :binary.at(batch.presence, i) == 0, do: 48, else: batch.stride
    binary_part(batch.data, i * batch.stride, n)
  end
end
