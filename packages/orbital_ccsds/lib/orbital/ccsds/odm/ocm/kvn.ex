defmodule Orbital.Ccsds.Ocm.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Ocm.Builder}
  alias Orbital.Ccsds.Syntax.{Kvn, Whitespace}
  def new(size), do: {Kvn.new(), %Builder{batch_size: size}}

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

  defp consume({:field, "CCSDS_OCM_VERS", v}, %{kind: nil, rank: -1} = b, n),
    do: Builder.version(b, v, n)

  defp consume(_, %{kind: nil, rank: -1}, n),
    do: ParseError.fail(:unsupported_message, n, "CCSDS_OCM_VERS")

  defp consume({:comment, t}, b, n), do: Builder.comment(b, t, n)
  defp consume({:field, k, v}, b, n), do: Builder.field(b, k, v, nil, n)

  defp consume({:raw, "META_START"}, %{kind: :header} = b, n),
    do: b |> Builder.close(:header, n) |> Builder.open(:metadata, n)

  for {kind, key} <- Builder.sections() do
    defp consume({:raw, unquote(String.upcase(key) <> "_START")}, b, n),
      do: Builder.open(b, unquote(kind), n)

    defp consume({:raw, unquote(String.upcase(key) <> "_STOP")}, b, n),
      do: Builder.close(b, unquote(kind), n)
  end

  defp consume({:raw, t}, _, n), do: ParseError.fail(:unexpected_line, n, t)
end
