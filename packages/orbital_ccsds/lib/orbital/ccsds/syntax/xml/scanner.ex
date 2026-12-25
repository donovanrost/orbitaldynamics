defmodule Orbital.Ccsds.Syntax.Xml.Scanner do
  @moduledoc false
  import Orbital.Ccsds.Syntax.Xml.Lexical, only: [invalid: 2]

  # Carry a quote or delimiter match across reads. Scan only newly supplied
  # bytes, so even a large quoted attribute delivered bytewise is linear.
  @limit 1_048_576
  def next("<!" <> _ = bytes, line), do: markup(bytes, line)
  def next("<?" <> rest, line), do: scan(rest, :pi, 0, "<?", line)
  def next("<" = bytes, _), do: {:more, {:prefix, bytes}}
  def next("<" <> rest, line), do: scan(rest, :tag, 0, "<", line)
  def next(bytes, line), do: scan(bytes, :text, 0, "", line)

  def resume({:prefix, prefix}, bytes, line), do: next(prefix <> bytes, line)
  def resume({type, mode, acc}, bytes, line), do: scan(bytes, type, mode, acc, line)

  defp markup("<!--" <> rest, line), do: scan(rest, :comment, 0, "<!--", line)
  defp markup("<![CDATA[" <> rest, line), do: scan(rest, :cdata, 0, "<![CDATA[", line)

  defp markup(bytes, line) do
    n = byte_size(bytes)

    if (n < 4 and binary_part("<!--", 0, n) == bytes) or
         (n < 9 and binary_part("<![CDATA[", 0, n) == bytes),
       do: {:more, {:prefix, bytes}},
       else: invalid(line, "XML")
  end

  defp scan(bytes, type, mode, acc, line) do
    case find(bytes, type, mode) do
      {:more, m} ->
        check(type, byte_size(acc) + byte_size(bytes), line)
        {:more, {type, m, acc <> bytes}}

      n ->
        len = byte_size(bytes) - n
        <<part::binary-size(^len), rest::binary>> = bytes
        check(type, byte_size(acc) + len, line)
        {type, acc <> part, rest}
    end
  end

  defp check(:text, n, line) when n > @limit, do: invalid(line, "text")
  defp check(:tag, n, line) when n > @limit + 16, do: invalid(line, "start tag")
  defp check(_, n, line) when n > @limit + 16, do: invalid(line, "XML")
  defp check(_, _, _), do: :ok

  defp find("", _, mode), do: {:more, mode}

  defp find(bytes, :text, _) do
    case :binary.match(bytes, "<") do
      {i, _} -> byte_size(bytes) - i
      _ -> {:more, 0}
    end
  end

  defp find(">" <> rest, :tag, 0), do: byte_size(rest)
  defp find(<<q, rest::binary>>, :tag, 0) when q in [34, 39], do: find(rest, :tag, q)
  defp find(<<q, rest::binary>>, :tag, q), do: find(rest, :tag, 0)
  defp find(<<"?", rest::binary>>, :pi, _), do: find(rest, :pi, 1)
  defp find(">" <> rest, :pi, 1), do: byte_size(rest)
  defp find("-" <> rest, :comment, 1), do: find(rest, :comment, 2)
  defp find("-" <> rest, :comment, 0), do: find(rest, :comment, 1)
  defp find(<<_, rest::binary>>, :comment, 2), do: byte_size(rest)
  defp find("]" <> rest, :cdata, n), do: find(rest, :cdata, min(2, n + 1))
  defp find(">" <> rest, :cdata, 2), do: byte_size(rest)
  defp find(<<_, rest::binary>>, :tag, q), do: find(rest, :tag, q)
  defp find(<<_, rest::binary>>, type, _), do: find(rest, type, 0)
end
