defmodule Orbital.Ccsds.Syntax.Whitespace do
  @moduledoc false
  # Most lines and fields have only ASCII padding. Preserve String.trim
  # semantics for non-ASCII whitespace at either boundary.
  def trim(text) do
    rest = leading(text)
    trailing(rest, byte_size(rest))
  end

  defp leading(<<c, rest::binary>>) when c in [9, 10, 11, 12, 13, 32], do: leading(rest)
  defp leading(<<c, _::binary>> = t) when c >= 128, do: String.trim_leading(t)
  defp leading(t), do: t
  defp trailing(_, 0), do: ""

  defp trailing(t, n) do
    case :binary.at(t, n - 1) do
      c when c in [9, 10, 11, 12, 13, 32] -> trailing(t, n - 1)
      c when c >= 128 -> String.trim_trailing(binary_part(t, 0, n))
      _ -> binary_part(t, 0, n)
    end
  end
end
