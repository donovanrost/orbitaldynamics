defmodule Orbital.Ccsds.ParseError do
  @moduledoc "A format violation with the source line, offending keyword and a machine-readable reason."
  defexception [:member, :segment, :line, :keyword, :reason, :message]

  @doc false
  def locate(%{segment: nil} = error, %{index: i}) when is_integer(i),
    do: %{error | segment: i, message: error.message <> " in segment #{i}"}

  def locate(error, _), do: error

  @doc false
  def member(error, i), do: %{error | member: i, message: error.message <> " in member #{i}"}

  @doc false
  def fail(reason, line, keyword) do
    raise __MODULE__,
      line: line,
      keyword: keyword,
      reason: reason,
      message: "#{reason} at line #{line || "unknown"} (#{keyword})"
  end
end
