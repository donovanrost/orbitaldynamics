defmodule Orbital.Ccsds.Syntax.Whitespace do
  @moduledoc false
  # Most lines and fields have only ASCII padding. Preserve String.trim
  # semantics for non-ASCII whitespace at either boundary.
  def trim(text) do
    text |> leading() |> trailing()
  end

  def leading(<<c, rest::binary>>) when c in [9, 10, 11, 12, 13, 32], do: leading(rest)
  def leading(<<c, _::binary>> = t) when c >= 128, do: String.trim_leading(t)
  def leading(t), do: t
  def trailing(""), do: ""

  def trailing(t) do
    case :binary.last(t) do
      c when c in 33..127 -> t
      _ -> trailing(t, byte_size(t))
    end
  end

  defp trailing(_, 0), do: ""

  defp trailing(t, n) do
    case :binary.at(t, n - 1) do
      c when c in [9, 10, 11, 12, 13, 32] -> trailing(t, n - 1)
      c when c >= 128 -> String.trim_trailing(binary_part(t, 0, n))
      _ -> binary_part(t, 0, n)
    end
  end
end
