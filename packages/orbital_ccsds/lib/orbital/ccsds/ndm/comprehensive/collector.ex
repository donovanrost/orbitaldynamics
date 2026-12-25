defmodule Orbital.Ccsds.Ndm.Comprehensive.Collector do
  @moduledoc false
  alias Orbital.Ccsds.Ndm.Comprehensive.History
  defstruct [:spec, :message]

  # Keep binary decoding on the same bounded input path as file decoding.
  def chunks(bytes) when byte_size(bytes) <= 65536, do: [bytes]

  def chunks(bytes),
    do:
      Stream.unfold(bytes, fn
        "" -> nil
        <<part::binary-size(65536), rest::binary>> -> {part, rest}
        last -> {last, ""}
      end)

  def event({:header, h}, spec),
    do: %__MODULE__{spec: spec, message: struct!(spec.model, header: h)}

  def event({:metadata, b}, a),
    do: %{a | message: %{a.message | metadata: b.fields, comments: b.comments}}

  def event({kind, b}, a) do
    msg =
      case a.spec.lists[kind] do
        nil -> Map.replace!(a.message, kind, b)
        key -> Map.update!(a.message, key, &[b | &1])
      end

    %{a | message: msg}
  end

  def event({:history_start, _, _, b}, acc), do: {acc, b, []}

  def event({:rows, kind, _, rows}, {a, b, batches}) do
    batch = if kind in a.spec.list_histories, do: rows, else: History.pack(rows)
    {a, b, [batch | batches]}
  end

  def event({:history_end, kind, _, count}, {acc, b, batches}) do
    rows =
      if kind in acc.spec.list_histories,
        do: List.flatten(Enum.reverse(batches)),
        else: History.new(batches, count)

    event({kind, %{b | rows: rows}}, acc)
  end

  def finish(%__MODULE__{spec: spec, message: msg}),
    do:
      Enum.reduce(
        Map.values(spec.lists),
        msg,
        &Map.update!(&2, &1, fn blocks -> Enum.reverse(blocks) end)
      )
end
