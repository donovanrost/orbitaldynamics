defmodule Orbital.Ccsds.Tdm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Tdm.Builder, Tdm.Fields}
  alias Orbital.Ccsds.Tdm.Collector
  def new(type, version, line), do: %{Builder.new(type, version, line) | sink: &Collector.event/2}
  defdelegate metadata(builder, line), to: Builder

  def finish(builder, line) do
    acc = Builder.finish(builder, line)
    if builder.collect, do: Collector.finish(acc), else: acc
  end

  # Two literal leaves with no attributes need no namespace or unit work.
  # All other observations, including split ones, use the regular callbacks.
  def shortcut(ns, "observation", bytes, line, %{stack: ["data" | _]} = s)
      when ns in ["", "urn:ccsds:schema:ndmxml"] do
    with {"EPOCH", [], epoch, "\n<" <> rest} <- simple_child(bytes),
         {key, [], text, "\n</observation>" <> tail} <- Orbital.Ccsds.Syntax.Xml.leaf(rest),
         true <- key != "EPOCH" do
      row =
        Builder.record(
          s.builder,
          key,
          Orbital.Ccsds.Syntax.Whitespace.trim(epoch),
          Orbital.Ccsds.Syntax.Whitespace.trim(text),
          :xml,
          line + 2
        )

      {tail, line + 3, %{s | builder: row}}
    else
      _ -> nil
    end
  end

  def shortcut(_, _, _, _, _), do: nil
  defp simple_child("\n<" <> rest), do: Orbital.Ccsds.Syntax.Xml.leaf(rest)
  defp simple_child(_), do: nil

  def container?(key), do: key in ~w(header metadata observation)

  def attribute?(tag, key, parent),
    do: parent == "observation" and tag in ~w(ANGLE_1 ANGLE_2 RHUMIDITY) and key == "units"

  def start(state, "data", "observation", _, _), do: %{state | row: %{}}
  def start(state, parent, "COMMENT", _, _) when parent in ~w(header metadata data), do: state

  def start(state, "observation", key, attrs, line) do
    unless key == "EPOCH" or Fields.canonical(key) != nil,
      do: ParseError.fail(:unknown_keyword, line, key)

    if attrs["units"] && attrs["units"] != if(key == "RHUMIDITY", do: "%", else: "deg"),
      do: ParseError.fail(:invalid_unit, line, key)

    if (key == "EPOCH" and state.row != %{}) or (key != "EPOCH" and map_size(state.row) != 1),
      do: ParseError.fail(:unexpected_block, line, key)

    state
  end

  def start(state, parent, key, _, line) when parent in ~w(header metadata) do
    keys = if parent == "header", do: Fields.header(), else: Fields.metadata()
    unless key in keys, do: ParseError.fail(:unknown_keyword, line, key)
    state
  end

  def start(_, _, key, _, line), do: ParseError.fail(:unexpected_block, line, key)

  def stop(state, "tdm", "header", _, line),
    do: %{state | builder: Builder.close_header(state.builder, line)}

  def stop(state, _, "COMMENT", value, line),
    do: %{state | builder: Builder.comment(state.builder, value, line)}

  def stop(state, parent, key, value, line) when parent in ~w(header metadata),
    do: %{state | builder: Builder.field(state.builder, key, value, line)}

  def stop(state, "segment", "metadata", _, line),
    do: %{state | builder: state.builder |> Builder.close_meta(line) |> Builder.data(line)}

  def stop(state, "segment", "data", _, line),
    do: %{state | builder: Builder.close_data(state.builder, line)}

  def stop(state, "observation", "EPOCH", value, _), do: %{state | row: %{epoch: value}}

  def stop(state, "observation", key, value, line),
    do: %{
      state
      | builder: Builder.record(state.builder, key, state.row.epoch, value, :xml, line),
        row: %{epoch: state.row.epoch, key: key}
    }

  def stop(state, "data", "observation", _, line) do
    unless Map.has_key?(state.row, :key),
      do: ParseError.fail(:missing_observation, line, "observation")

    state
  end

  def stop(state, _, _, _, _), do: state
end
