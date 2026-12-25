defmodule Orbital.Ccsds.Oem.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Oem.Builder, Odm.Fields}
  alias Orbital.Ccsds.Syntax.{Kvn, Whitespace}
  def new(size), do: {Kvn.new(), %Builder{batch_size: size, collect: false}}

  def feed({cursor, b}, bytes, a, f) do
    {cursor, b} = Kvn.feed_lf(cursor, bytes, %{b | acc: a, sink: f}, &line/3)
    {{cursor, %{b | acc: nil, sink: nil}}, b.acc}
  end

  def finish({cursor, b}, a, f) do
    {b, n} = Kvn.finish(cursor, %{b | acc: a, sink: f}, &line/3)
    unless b.version, do: ParseError.fail(:unsupported_message, n, "header")
    Builder.finish(b, n)
  end

  defp line(raw, b, n) do
    case Whitespace.trim(raw) do
      "" -> b
      <<c, _::binary>> = text when c in ?0..?9 and b.mode == :data -> Builder.raw(b, text, n)
      text -> consume(Kvn.token(text), b, n)
    end
  end

  defp consume({:field, "CCSDS_OEM_VERS", v}, %{version: nil} = b, n) do
    %{
      Builder.new(:oem, v, n)
      | batch_size: b.batch_size,
        collect: false,
        sink: b.sink,
        acc: b.acc
    }
  end

  defp consume(_, %{version: nil}, n), do: ParseError.fail(:unsupported_message, n, "header")
  defp consume({:comment, text}, b, _), do: Builder.comment(b, text)
  defp consume({:raw, "META_START"}, b, n), do: Builder.start_meta(b, n)
  defp consume({:raw, "META_STOP"}, b, n), do: Builder.stop_meta(b, n)
  defp consume({:raw, "COVARIANCE_START"}, b, n), do: Builder.start_cov(b, n)
  defp consume({:raw, "COVARIANCE_STOP"}, b, n), do: Builder.stop_cov(b, n)
  defp consume({:raw, text}, b, n), do: Builder.raw(b, text, n)

  defp consume({:field, key, text}, b, n) do
    if b.mode == :cov and key not in ["EPOCH", "COV_REF_FRAME"],
      do: ParseError.fail(:unexpected_block, n, key)

    {v, unit} = if Fields.unit(key), do: Kvn.split_unit(text), else: {text, nil}
    Builder.put(b, key, v, unit, n)
  end
end
