defmodule Orbital.Workspace.Rename.Scanner do
  @moduledoc """
  Splits Elixir source text into code, comment and string segments.

  This is a light lexer, not a parser. It knows `#` comments, `"` and `'` strings with
  escapes and `\#{}` interpolation (the interpolated code is returned as code segments),
  heredocs, sigils and `?c` character literals. Segments are `{type, start, stop}` byte ranges
  (`stop` exclusive) in source order that cover the whole text, with type `:code`,
  `:comment`, `:string` (any quoted literal, sigils included).
  """

  @type segment :: {:code | :comment | :string, non_neg_integer(), non_neg_integer()}

  @specials ["#", "\"", "'", "~", "?", "{", "}"]

  @doc "Scans `source` into segments."
  @spec scan(binary()) :: [segment()]
  def scan(source) do
    {segments, _pos} = code(source, 0, 0, nil, [])
    segments |> Enum.reverse() |> merge()
  end

  # Scans code from `pos`. With a `depth` (inside an interpolation) it returns at the `}`
  # that closes the interpolation; `depth` counts open braces.
  defp code(source, pos, run_start, depth, acc) do
    size = byte_size(source)

    case :binary.match(source, @specials, scope: {pos, size - pos}) do
      :nomatch ->
        {[{:code, run_start, size} | acc], size}

      {at, 1} ->
        char = :binary.at(source, at)
        special(char, source, at, run_start, depth, acc)
    end
  end

  defp special(?#, source, at, run_start, depth, acc) do
    stop = line_end(source, at)
    code(source, stop, stop, depth, [{:comment, at, stop}, {:code, run_start, at} | acc])
  end

  defp special(?{, source, at, run_start, depth, acc),
    do: code(source, at + 1, run_start, depth && depth + 1, acc)

  defp special(?}, source, at, run_start, depth, acc) do
    cond do
      is_nil(depth) -> code(source, at + 1, run_start, nil, acc)
      depth == 0 -> {[{:code, run_start, at} | acc], at}
      true -> code(source, at + 1, run_start, depth - 1, acc)
    end
  end

  defp special(??, source, at, run_start, depth, acc) do
    prev = if at > 0, do: :binary.at(source, at - 1), else: ?\s

    if word_char?(prev) or at + 1 >= byte_size(source) do
      code(source, at + 1, run_start, depth, acc)
    else
      skip = if :binary.at(source, at + 1) == ?\\, do: 3, else: 2
      code(source, min(at + skip, byte_size(source)), run_start, depth, acc)
    end
  end

  defp special(?~, source, at, run_start, depth, acc) do
    case sigil_open(source, at) do
      nil ->
        code(source, at + 1, run_start, depth, acc)

      {content_start, close} ->
        stop = find_close(source, content_start, close)
        {acc, resume} = string_segment(source, at, stop, acc, run_start)
        code(source, resume, resume, depth, acc)
    end
  end

  defp special(quote_char, source, at, run_start, depth, acc) when quote_char in [?", ?'] do
    delimiter = <<quote_char>>

    if binary_part(source, at, min(3, byte_size(source) - at)) ==
         delimiter <> delimiter <> delimiter do
      stop = find_heredoc_close(source, at + 3, delimiter)
      {acc, resume} = string_segment(source, at, stop, acc, run_start)
      code(source, resume, resume, depth, acc)
    else
      {segments, stop} = quoted(source, at + 1, delimiter, at, [{:code, run_start, at} | acc])
      code(source, stop, stop, depth, segments)
    end
  end

  # A `"` or `'` string: emits string pieces and the code of interpolations.
  defp quoted(source, pos, delimiter, piece_start, acc) do
    size = byte_size(source)

    pattern = :binary.compile_pattern(["\\", delimiter, "\#{"])

    case :binary.match(source, pattern, scope: {pos, size - pos}) do
      :nomatch ->
        {[{:string, piece_start, size} | acc], size}

      {at, 1} ->
        char = :binary.at(source, at)

        if char == ?\\ do
          quoted(source, min(at + 2, size), delimiter, piece_start, acc)
        else
          {[{:string, piece_start, at + 1} | acc], at + 1}
        end

      {at, 2} ->
        {inner, close_at} =
          code(source, at + 2, at + 2, 0, [{:string, piece_start, at + 2} | acc])

        quoted(source, min(close_at, size), delimiter, close_at, inner)
    end
  end

  # Records a heredoc/sigil as one string segment. Code before it is closed first.
  defp string_segment(_source, at, stop, acc, run_start),
    do: {[{:string, at, stop}, {:code, run_start, at} | acc], stop}

  defp sigil_open(source, at) do
    rest = binary_part(source, at + 1, min(8, byte_size(source) - at - 1))

    case rest do
      <<letter, delim::binary>> when letter in ?a..?z or letter in ?A..?Z ->
        case delim do
          <<"\"\"\"", _::binary>> -> {at + 5, :heredoc_double}
          <<"'''", _::binary>> -> {at + 5, :heredoc_single}
          <<open, _::binary>> -> sigil_delimiter(open, at + 3)
          <<>> -> nil
        end

      _other ->
        nil
    end
  end

  defp sigil_delimiter(?(, content), do: {content, ?)}
  defp sigil_delimiter(?[, content), do: {content, ?]}
  defp sigil_delimiter(?{, content), do: {content, ?}}
  defp sigil_delimiter(?<, content), do: {content, ?>}

  defp sigil_delimiter(open, content) when open in [?/, ?|, ?", ?', ?!, ?%, ?@, ?`, ?^],
    do: {content, open}

  defp sigil_delimiter(_open, _content), do: nil

  defp find_close(source, pos, :heredoc_double), do: find_heredoc_close(source, pos, "\"")
  defp find_close(source, pos, :heredoc_single), do: find_heredoc_close(source, pos, "'")

  defp find_close(source, pos, close) do
    size = byte_size(source)

    case :binary.match(source, [<<close>>, "\\"], scope: {pos, size - pos}) do
      :nomatch ->
        size

      {at, 1} ->
        if :binary.at(source, at) == ?\\,
          do: find_close(source, min(at + 2, size), close),
          else: at + 1
    end
  end

  # The closing delimiter of a heredoc is the first line that starts (after blanks) with the
  # triple delimiter.
  defp find_heredoc_close(source, pos, delimiter) do
    triple = String.duplicate(delimiter, 3)
    size = byte_size(source)

    case Regex.run(~r/\n[ \t]*#{Regex.escape(triple)}/, source, return: :index, offset: pos) do
      [{at, len}] -> min(at + len, size)
      nil -> size
    end
  end

  defp line_end(source, at) do
    case :binary.match(source, "\n", scope: {at, byte_size(source) - at}) do
      {newline, 1} -> newline
      :nomatch -> byte_size(source)
    end
  end

  defp word_char?(char),
    do: char in ?a..?z or char in ?A..?Z or char in ?0..?9 or char == ?_

  # Drops empty segments and joins adjacent segments of the same type.
  defp merge(segments) do
    segments
    |> Enum.reject(fn {_type, start, stop} -> stop <= start end)
    |> Enum.reduce([], fn
      {type, start, stop}, [{type, prev_start, start} | rest] -> [{type, prev_start, stop} | rest]
      segment, acc -> [segment | acc]
    end)
    |> Enum.reverse()
  end
end
