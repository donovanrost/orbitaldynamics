defmodule Orbital.Ccsds.Ndm.Comprehensive.Collector do
  @moduledoc false
  alias Orbital.Ccsds.Ndm.Comprehensive.History
  # Keep binary decoding on the same bounded input path as file decoding.
  def chunks(bytes) when byte_size(bytes) <= 65536, do: [bytes]

  def chunks(bytes),
    do:
      Stream.unfold(bytes, fn
        "" -> nil
        <<part::binary-size(65536), rest::binary>> -> {part, rest}
        last -> {last, ""}
      end)

  def event({:header, h}, spec), do: {spec, struct!(spec.model, header: h)}

  def event({:metadata, b}, {spec, msg}),
    do: {spec, %{msg | metadata: b.fields, comments: b.comments}}

  def event({kind, b}, {spec, msg}) do
    case spec.lists[kind] do
      nil -> {spec, Map.replace!(msg, kind, b)}
      key -> {spec, Map.update!(msg, key, &[b | &1])}
    end
  end

  def event({:history_start, _, _, b}, acc), do: {acc, b, []}
  def event({:rows, :maneuver, _, rows}, {acc, b, batches}), do: {acc, b, [rows | batches]}
  def event({:rows, _, _, rows}, {acc, b, batches}), do: {acc, b, [History.pack(rows) | batches]}

  def event({:history_end, kind, _, count}, {acc, b, batches}) do
    rows =
      if kind == :maneuver,
        do: List.flatten(Enum.reverse(batches)),
        else: History.new(batches, count)

    event({kind, %{b | rows: rows}}, acc)
  end

  def finish({spec, msg}),
    do:
      Enum.reduce(
        Map.values(spec.lists),
        msg,
        &Map.update!(&2, &1, fn blocks -> Enum.reverse(blocks) end)
      )
end
