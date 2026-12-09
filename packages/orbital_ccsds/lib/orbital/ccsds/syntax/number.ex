defmodule Orbital.Ccsds.Number do
  @moduledoc false
  alias Orbital.Ccsds.ParseError

  def read(text, line, key) do
    digits =
      case text do
        <<sign, rest::binary>> when sign in [?-, ?+] -> rest
        _ -> text
      end

    case numeric_kind(digits) do
      :integer -> :erlang.binary_to_integer(text) * 1.0
      :float -> :erlang.binary_to_float(text)
      :invalid -> ParseError.fail(:invalid_number, line, key)
    end
  rescue
    _ in [ArgumentError, ArithmeticError] -> ParseError.fail(:invalid_number, line, key)
  end

  defp numeric_kind(<<d, rest::binary>>) when d in ?0..?9, do: integer_part(rest, 1)
  defp numeric_kind(_), do: :invalid
  defp integer_part("", _), do: :integer
  defp integer_part(<<d, rest::binary>>, n) when d in ?0..?9, do: integer_part(rest, n + 1)
  defp integer_part(<<".", d, rest::binary>>, n) when d in ?0..?9, do: fractional(rest, n)
  defp integer_part(_, _), do: :invalid
  defp fractional("", _), do: :float
  defp fractional(<<d, rest::binary>>, n) when d in ?0..?9, do: fractional(rest, n)
  defp fractional(<<e, rest::binary>>, 1) when e in [?e, ?E], do: exponent(rest)
  defp fractional(_, _), do: :invalid
  defp exponent(<<sign, rest::binary>>) when sign in [?+, ?-], do: exponent_digits(rest)
  defp exponent(rest), do: exponent_digits(rest)

  defp exponent_digits(<<d, rest::binary>>) when d in ?0..?9 do
    if all_digits?(rest), do: :float, else: :invalid
  end

  defp exponent_digits(_), do: :invalid
  defp all_digits?(""), do: true
  defp all_digits?(<<d, rest::binary>>) when d in ?0..?9, do: all_digits?(rest)
  defp all_digits?(_), do: false

  def format(n) when is_integer(n), do: Integer.to_string(n)

  def format(n) when is_float(n) do
    short =
      if abs(n) < 1.0e14 and n == trunc(n),
        do: :erlang.float_to_binary(n, decimals: 1),
        else: :erlang.float_to_binary(n, [:short])

    if digits_in_mantissa(short, 0) <= 16 do
      short
    else
      # Nearest sixteen-digit decimal can exceed the largest finite binary64.
      case :erlang.float_to_binary(n, scientific: 15) do
        "1.797693134862316e+308" -> "1.797693134862315e+308"
        "-1.797693134862316e+308" -> "-1.797693134862315e+308"
        value -> value
      end
    end
  end

  defp digits_in_mantissa("", n), do: n
  defp digits_in_mantissa("e" <> _, n), do: n

  defp digits_in_mantissa(<<d, rest::binary>>, n) when d in ?0..?9,
    do: digits_in_mantissa(rest, n + 1)

  defp digits_in_mantissa(<<_, rest::binary>>, n), do: digits_in_mantissa(rest, n)
end
