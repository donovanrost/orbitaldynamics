defmodule Orbital.Ccsds.Syntax.Kvn do
  @moduledoc false
  import Orbital.Ccsds.Syntax.Whitespace, only: [trim: 1, leading: 1, trailing: 1]
  alias Orbital.Ccsds.ParseError

  # Physical lines in the 254-byte profile. Commit a break immediately,
  # swallowing its complementary byte even if it arrives on the next read.
  def new, do: {"", nil, 1}

  # Orbit messages split only at LF, including the LF of CRLF. Carry the
  # unfinished physical line across feeds, as in the tracking profile.
  def feed_lf({carry, _, n}, bytes, acc, fun) do
    {tail, _, n, acc} = chunk_lines(bytes, carry, n, acc, "\n", fun)
    {{tail, nil, n}, acc}
  end

  def feed({carry, skip, n}, bytes, acc, fun) do
    bytes =
      case bytes do
        <<^skip, rest::binary>> -> rest
        _ -> bytes
      end

    pattern =
      if :binary.match(bytes, "\r") == :nomatch,
        do: "\n",
        else: :binary.compile_pattern(["\r", "\n"])

    {tail, skip, n, acc} = chunk_lines(bytes, carry, n, acc, pattern, fun)
    {{tail, skip, n}, acc}
  end

  def finish({"", _, n}, acc, _), do: {acc, max(1, n - 1)}
  def finish({carry, _, n}, acc, fun), do: {fun.(carry, acc, n), n}

  defp chunk_lines(bytes, carry, n, b, pattern, fun) do
    case :binary.match(bytes, pattern) do
      {len, _} ->
        check_length(byte_size(carry) + len, n, b)
        <<text::binary-size(^len), ending, rest::binary>> = bytes
        b = fun.(join(carry, text), b, n)
        other = if ending == 10, do: 13, else: 10

        case rest do
          "" -> {"", other, n + 1, b}
          <<^other, tail::binary>> -> chunk_lines(tail, "", n + 1, b, pattern, fun)
          _ -> chunk_lines(rest, "", n + 1, b, pattern, fun)
        end

      :nomatch ->
        check_length(byte_size(carry) + byte_size(bytes), n, b)
        {join(carry, bytes), nil, n, b}
    end
  end

  defp join("", text), do: text
  defp join(carry, text), do: carry <> text
  defp check_length(length, _, _) when length <= 254, do: :ok

  defp check_length(length, _, %{line_limit: limit}) when length <= limit, do: :ok

  defp check_length(_, n, b) do
    ParseError.fail(:invalid_line, n, "KVN")
  rescue
    e in ParseError -> raise ParseError.locate(e, b)
  end

  # ODM splits only on LF. Its bare CR semantics differ from the tracking profile.
  def reduce(bytes, acc, fun, max_length \\ :unlimited), do: lines(bytes, acc, fun, 1, max_length)
  # ADM and CDM permit CR, LF and either two-character pair. Validate before trimming
  # so controls in padding and overlength blank lines retain their locations.
  def reduce_ascii(bytes, acc, fun) do
    bytes =
      if :binary.match(bytes, "\r") == :nomatch,
        do: bytes,
        else: String.replace(bytes, ["\r\n", "\n\r", "\r"], "\n")

    case Regex.run(~r/[^ -~\n]/, bytes, return: :index) do
      [{offset, _}] ->
        prefix = binary_part(bytes, 0, offset)
        line = length(:binary.matches(prefix, "\n")) + 1
        raw = Enum.at(:binary.split(bytes, "\n", [:global]), line - 1)
        key = raw |> :binary.split("=") |> hd() |> String.trim()
        Orbital.Ccsds.ParseError.fail(:invalid_character, line, key)

      nil ->
        lines(bytes, acc, fun, 1, :ascii)
    end
  end

  defp lines("", acc, _fun, n, _), do: {acc, n - 1}

  defp lines(bytes, acc, fun, n, max_length) do
    {text, rest} =
      case :binary.match(bytes, "\n") do
        {len, _} ->
          <<head::binary-size(^len), ?\n, tail::binary>> = bytes
          {head, tail}

        :nomatch ->
          {bytes, ""}
      end

    if is_integer(max_length) and byte_size(text) > max_length,
      do: Orbital.Ccsds.ParseError.fail(:invalid_line, n, "KVN")

    acc =
      case max_length do
        :ascii ->
          ascii_line(text, acc, fun, n)

        _ ->
          text = trim(text)
          if text == "", do: acc, else: fun.(token(text), acc, n)
      end

    lines(rest, acc, fun, n + 1, max_length)
  end

  defp ascii_line(raw, acc, fun, line) do
    if byte_size(raw) > 254, do: Orbital.Ccsds.ParseError.fail(:invalid_line, line, "KVN")

    case trim_left(raw) do
      "" ->
        acc

      "COMMENT " <> text ->
        fun.({:comment, text}, acc, line)

      "COMMENT" ->
        fun.({:comment, ""}, acc, line)

      text ->
        case :binary.match(text, "=") do
          {n, _} ->
            <<key::binary-size(^n), ?=, value::binary>> = text
            fun.({:field, trim_padding(key), trim_padding(trim_left(value))}, acc, line)

          :nomatch ->
            fun.({:raw, text}, acc, line)
        end
    end
  end

  defp trim_left(" " <> rest), do: trim_left(rest)
  defp trim_left(text), do: text
  def trim_padding(""), do: ""

  def trim_padding(text) do
    if :binary.last(text) == 32, do: trim_right(text, byte_size(text) - 1), else: text
  end

  # Padded KVN keys often occupy a complete column. Match the padding
  # directly without allocating a sub-binary for each block of spaces.
  defp trim_right(_, 0), do: ""

  defp trim_right(text, n) do
    case text do
      <<_::binary-size(^n - 16), "                ", _::binary>> -> trim_right(text, n - 16)
      <<_::binary-size(^n - 4), "    ", _::binary>> -> trim_right(text, n - 4)
      <<_::binary-size(^n - 1), 32, _::binary>> -> trim_right(text, n - 1)
      _ -> binary_part(text, 0, n)
    end
  end

  def token("COMMENT"), do: {:comment, ""}
  def token(<<"COMMENT", c, rest::binary>>) when c in [32, 9], do: {:comment, String.trim(rest)}

  def token(text) do
    case :binary.match(text, "=") do
      {len, _} ->
        <<key::binary-size(^len), ?=, value::binary>> = text
        {:field, trailing(key), leading(value)}

      :nomatch ->
        {:raw, text}
    end
  end

  def split_unit(value) do
    if value != "" and :binary.last(value) == ?], do: parse_unit(value), else: {value, nil}
  end

  defp parse_unit(value) do
    case Regex.run(~r/^(.*?)\s*\[([^\[\]]+)\]\z/, value, capture: :all_but_first) do
      [v, u] -> {String.trim_trailing(v), u}
      nil -> {value, nil}
    end
  end
end
