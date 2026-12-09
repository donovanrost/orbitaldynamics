defmodule Orbital.Ccsds.Syntax.Kvn do
  @moduledoc false
  def reduce(bytes, acc, fun, max_length \\ :unlimited), do: lines(bytes, acc, fun, 1, max_length)
  defp lines("", acc, _fun, n, _), do: {acc, n - 1}

  defp lines(bytes, acc, fun, n, max_length) do
    {text, rest} =
      case :binary.split(bytes, "\n") do
        [head, tail] -> {head, tail}
        [head] -> {head, ""}
      end

    if is_integer(max_length) and byte_size(text) > max_length,
      do: Orbital.Ccsds.ParseError.fail(:invalid_line, n, "KVN")

    text = String.trim(text)
    acc = if text == "", do: acc, else: fun.(token(text), acc, n)
    lines(rest, acc, fun, n + 1, max_length)
  end

  defp token("COMMENT"), do: {:comment, ""}
  defp token(<<"COMMENT", c, rest::binary>>) when c in [32, 9], do: {:comment, String.trim(rest)}

  defp token(text) do
    case :binary.split(text, "=") do
      [key, value] ->
        {:field, String.trim(key), String.trim(value)}

      [_] ->
        {:raw, text}
    end
  end

  def split_unit(value) do
    case Regex.run(~r/^(.*?)\s*\[([^\[\]]+)\]\z/, value, capture: :all_but_first) do
      [v, u] -> {String.trim_trailing(v), u}
      nil -> {value, nil}
    end
  end
end
