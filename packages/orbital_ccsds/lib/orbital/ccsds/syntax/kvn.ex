defmodule Orbital.Ccsds.Syntax.Kvn do
  @moduledoc false
  def reduce(bytes, acc, fun), do: lines(bytes, acc, fun, 1)
  defp lines("", acc, _fun, n), do: {acc, n - 1}

  defp lines(bytes, acc, fun, n) do
    {text, rest} =
      case :binary.split(bytes, "\n") do
        [head, tail] -> {String.trim(head), tail}
        [head] -> {String.trim(head), ""}
      end

    acc = if text == "", do: acc, else: fun.(token(text), acc, n)
    lines(rest, acc, fun, n + 1)
  end

  defp token("COMMENT"), do: {:comment, ""}
  defp token(<<"COMMENT", c, rest::binary>>) when c in [32, 9], do: {:comment, String.trim(rest)}

  defp token(text) do
    case :binary.split(text, "=") do
      [key, value] ->
        key = String.trim(key)
        {v, u} = unit(key, String.trim(value))
        {:field, key, v, u}

      [_] ->
        {:raw, text}
    end
  end

  defp unit("USER_DEFINED_" <> _, value), do: {value, nil}

  defp unit(_, value) do
    case Regex.run(~r/^(.*?)\s*\[([^\[\]]+)\]\z/, value, capture: :all_but_first) do
      [v, u] -> {String.trim_trailing(v), u}
      nil -> {value, nil}
    end
  end
end
