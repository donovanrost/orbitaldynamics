defmodule Orbital.Ccsds.Tdm.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Tdm.Builder}

  alias Orbital.Ccsds.Syntax.{Kvn, Whitespace}

  def new(size), do: {Kvn.new(), %Builder{batch_size: size}}

  def feed({cursor, b}, bytes, acc, sink) do
    {cursor, b} = Kvn.feed(cursor, bytes, %{b | acc: acc, sink: sink}, &line/3)
    {{cursor, %{b | acc: nil, sink: nil}}, b.acc}
  end

  def finish({cursor, b}, acc, sink) do
    {b, n} = Kvn.finish(cursor, %{b | acc: acc, sink: sink}, &line/3)
    complete(b, n)
  end

  defp complete(b, n) do
    Builder.finish(b, n)
  rescue
    e in ParseError -> raise ParseError.locate(e, b)
  end

  defp line(raw, b, n) do
    case Whitespace.trim(raw) do
      "" -> b
      text when b.mode == :data -> observation(text, b, n)
      text -> consume(Kvn.token(text), b, n)
    end
  rescue
    e in ParseError -> raise ParseError.locate(e, b)
  end

  # Match the common unpadded production without allocating a field token.
  for key <- Orbital.Ccsds.Tdm.Fields.observations() do
    defp observation(unquote(key <> " = ") <> value, b, n),
      do: split(unquote(key), Whitespace.leading(value), b, n)
  end

  defp observation(text, b, n), do: consume(Kvn.token(text), b, n)

  defp consume({:field, "CCSDS_TDM_VERS", value}, %{version: nil} = b, line) do
    %{b | version: Builder.new(:tdm, value, line).version}
  end

  defp consume(_, %{version: nil}, line),
    do: ParseError.fail(:unsupported_message, line, "CCSDS_TDM_VERS")

  defp consume({:comment, text}, builder, line), do: Builder.comment(builder, text, line)
  defp consume({:raw, "META_START"}, builder, line), do: Builder.metadata(builder, line)
  defp consume({:raw, "META_STOP"}, builder, line), do: Builder.close_meta(builder, line)
  defp consume({:raw, "DATA_START"}, builder, line), do: Builder.data(builder, line)
  defp consume({:raw, "DATA_STOP"}, builder, line), do: Builder.close_data(builder, line)
  defp consume({:raw, key}, _, line), do: ParseError.fail(:unexpected_block, line, key)

  defp consume({:field, key, value}, %{mode: :data} = builder, line),
    do: split(key, value, builder, line)

  defp consume({:field, key, value}, builder, line), do: Builder.field(builder, key, value, line)

  defp split(key, value, builder, line) do
    case :binary.split(value, " ") do
      [epoch, number] ->
        Builder.record(builder, key, epoch, Whitespace.leading(number), :kvn, line)

      _ ->
        ParseError.fail(:invalid_observation, line, key)
    end
  end
end
