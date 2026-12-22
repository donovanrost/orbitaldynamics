defmodule Orbital.Ccsds.Syntax.Xml.Lexical do
  @moduledoc false
  alias Orbital.Ccsds.ParseError

  def invalid(line, key \\ "XML"), do: ParseError.fail(:invalid_xml, line, key)

  def space(<<"\n", rest::binary>>, line), do: space(rest, line + 1)
  def space(<<c, rest::binary>>, line) when c in [9, 32], do: space(rest, line)
  def space(bytes, line), do: {bytes, line}

  def lines(<<>>, line), do: line
  def lines(<<"\n", rest::binary>>, line), do: lines(rest, line + 1)
  def lines(<<_, rest::binary>>, line), do: lines(rest, line)

  def take(bytes, delimiter, line) do
    case :binary.split(bytes, delimiter) do
      [part, rest] -> {part, rest, lines(part, line)}
      [_] -> invalid(lines(bytes, line))
    end
  end

  # XML 1.0 (fifth edition), productions 2, 4 and 4a. Parse NCNames
  # separately so a QName has at most one colon and two nonempty parts.
  defguardp char(c)
            when c in [9, 10, 13] or c in 32..0xD7FF or c in 0xE000..0xFFFD or
                   c in 0x10000..0x10FFFF

  defguardp initial(c) when c in ?a..?z or c in ?A..?Z or c == ?_

  defguardp wide(c)
            when c in 0xC0..0xD6 or c in 0xD8..0xF6 or c in 0xF8..0x2FF or c in 0x370..0x37D or
                   c in 0x37F..0x1FFF or c in 0x200C..0x200D or c in 0x2070..0x218F or
                   c in 0x2C00..0x2FEF or c in 0x3001..0xD7FF or c in 0xF900..0xFDCF or
                   c in 0xFDF0..0xFFFD or c in 0x10000..0xEFFFF

  def name(bytes, line) do
    n =
      case bytes do
        <<c, rest::binary>> when initial(c) -> tail(rest, 1)
        <<c::utf8, rest::binary>> when wide(c) -> tail(rest, byte_size(<<c::utf8>>))
        _ -> invalid(line)
      end

    <<key::binary-size(^n), rest::binary>> = bytes
    {key, rest}
  end

  defp tail(<<c, rest::binary>>, n) when initial(c) or c in ?0..?9 or c in [?., ?-],
    do: tail(rest, n + 1)

  defp tail(<<c::utf8, rest::binary>>, n)
       when wide(c) or c == 0xB7 or c in 0x300..0x36F or c in 0x203F..0x2040,
       do: tail(rest, n + byte_size(<<c::utf8>>))

  defp tail(_, n), do: n

  def qname(bytes, line) do
    case name(bytes, line) do
      {prefix, <<":", rest::binary>>} ->
        {key, rest} = name(rest, line)
        {{prefix, key}, rest}

      pair ->
        pair
    end
  end

  def validate(<<>>, _), do: :ok
  def validate(<<"\n", rest::binary>>, line), do: validate(rest, line + 1)
  def validate(<<c::utf8, rest::binary>>, line) when char(c), do: validate(rest, line)
  def validate(_, line), do: invalid(line)

  def decode(raw, line, mode) do
    validate(raw, line)
    if mode == :attribute and :binary.match(raw, "<") != :nomatch, do: invalid(line)
    if mode == :text and :binary.match(raw, "]]>") != :nomatch, do: invalid(line)
    expand(raw, line, mode, <<>>)
  end

  defp expand(bytes, line, mode, acc) do
    case :binary.split(bytes, "&") do
      [literal] ->
        acc <> normalize(literal, mode)

      [literal, tail] ->
        line = lines(literal, line)
        {ref, rest, _} = take(tail, ";", line)

        expand(
          rest,
          line,
          mode,
          <<acc::binary, normalize(literal, mode)::binary, reference(ref, line)::utf8>>
        )
    end
  end

  defp normalize(text, :attribute), do: :binary.replace(text, ["\t", "\n"], " ", [:global])
  defp normalize(text, :text), do: text
  defp reference("lt", _), do: ?<
  defp reference("gt", _), do: ?>
  defp reference("amp", _), do: ?&
  defp reference("quot", _), do: ?"
  defp reference("apos", _), do: ?'
  defp reference("#x" <> digits, line), do: number(digits, 16, 0, line)
  defp reference("#" <> digits, line), do: number(digits, 10, 0, line)
  defp reference(_, line), do: invalid(line)

  defp number("", _, n, _) when char(n), do: n

  defp number(<<c, rest::binary>>, base, n, line) when n <= 0x10FFFF do
    digit =
      cond do
        c in ?0..?9 -> c - ?0
        base == 16 and c in ?a..?f -> c - ?a + 10
        base == 16 and c in ?A..?F -> c - ?A + 10
        true -> invalid(line)
      end

    number(rest, base, n * base + digit, line)
  end

  defp number(_, _, _, line), do: invalid(line)
end
