defmodule Orbital.Ccsds.Ndm.Comprehensive.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Ndm.Comprehensive.Builder}
  alias Orbital.Ccsds.Syntax.{Kvn, Whitespace}
  def new(size, spec), do: {Kvn.new(), %{Builder.new(spec) | batch_size: size}}

  def feed({cursor, b}, bytes, acc, sink) do
    {cursor, b} = Kvn.feed(cursor, bytes, %{b | acc: acc, sink: sink}, &line/3)
    {{cursor, %{b | acc: nil, sink: nil}}, b.acc}
  end

  def finish({cursor, b}, a, f) do
    {b, n} = Kvn.finish(cursor, %{b | acc: a, sink: f}, &line/3)
    Builder.finish(b, n)
  end

  defp line(raw, b, n) do
    case Whitespace.trim(raw) do
      "" ->
        b

      <<c, _::binary>> = text when c in ?0..?9 or c in [?+, ?-, ?.] ->
        Builder.line(b, text, n)

      text ->
        unless String.valid?(text, :fast_ascii), do: ParseError.fail(:invalid_encoding, n, "KVN")
        consume(Kvn.token(text), b, n)
    end
  rescue
    e in ParseError -> raise ParseError.locate(e, b)
  end

  defp consume({:field, id, v}, %{spec: %{id: id}, kind: nil, rank: -1} = b, n),
    do: Builder.version(b, v, n)

  defp consume(_, %{kind: nil, rank: -1} = b, n),
    do: ParseError.fail(:unsupported_message, n, b.spec.id)

  defp consume({:comment, t}, b, n), do: Builder.comment(b, t, n)
  defp consume({:field, k, v}, b, n), do: Builder.field(b, k, v, nil, n)

  defp consume({:raw, "META_START"}, %{kind: :header} = b, n),
    do: b |> Builder.close(:header, n) |> Builder.open(:metadata, n)

  defp consume({:raw, t}, b, n) do
    sections =
      if Keyword.has_key?(b.spec.sections, :determination),
        do: [{:sensor, "sensor"} | b.spec.sections],
        else: b.spec.sections

    case String.split(t, "_") do
      [name, action] when action in ["START", "STOP"] ->
        kind =
          Enum.find_value(sections, fn {kind, key} -> if String.upcase(key) == name, do: kind end) ||
            ParseError.fail(:unexpected_line, n, t)

        if action == "START", do: Builder.open(b, kind, n), else: Builder.close(b, kind, n)

      _ ->
        ParseError.fail(:unexpected_line, n, t)
    end
  end
end
