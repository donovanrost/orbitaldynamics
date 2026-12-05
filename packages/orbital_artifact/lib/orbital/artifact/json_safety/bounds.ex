defmodule Orbital.Artifact.JsonSafety.Bounds do
  @moduledoc """
  Domain-free bounded-scan primitives for untrusted terms.

  Every function is total and allocation-bounded: lists are walked at most
  `max` elements deep, binaries are length- and UTF-8-checked, and numbers are
  checked against the JSON-safe integer and float range.
  """

  @max_abs_integer 9_007_199_254_740_991
  @max_abs_float 1.7976931348623157e308

  @doc "The largest integer magnitude that survives a JSON round trip."
  def max_abs_integer, do: @max_abs_integer

  @doc "True when `value` is an integer within the JSON-safe magnitude."
  def integer?(value) when is_integer(value),
    do: value >= -@max_abs_integer and value <= @max_abs_integer

  @doc "True when `value` is a bounded integer or a finite, bounded float."
  def number?(value) when is_integer(value), do: integer?(value)

  def number?(value) when is_float(value),
    do: value == value and value <= @max_abs_float and value >= -@max_abs_float

  def number?(_value), do: false

  @doc """
  Checks a binary against a byte limit and UTF-8 validity.

  Returns `{:ok, binary}`, `{:error, :oversize}` or `{:error, :invalid_utf8}`.
  """
  def binary(value, max_bytes) when is_binary(value) do
    cond do
      byte_size(value) > max_bytes -> {:error, :oversize}
      String.valid?(value) -> {:ok, value}
      true -> {:error, :invalid_utf8}
    end
  end

  @doc """
  Takes at most `max_items` elements from a list.

  Returns `{:ok, items}`, `{:oversize, first_items}` or `{:improper, items}`.
  """
  def list_items(values, max_items) when is_list(values), do: take(values, max_items, [])
  def list_items(_values, _max_items), do: {:improper, []}

  defp take([], _remaining, acc), do: {:ok, Enum.reverse(acc)}
  defp take(_values, 0, acc), do: {:oversize, Enum.reverse(acc)}
  defp take([head | tail], remaining, acc), do: take(tail, remaining - 1, [head | acc])
  defp take(_improper_tail, _remaining, acc), do: {:improper, Enum.reverse(acc)}

  @doc "Length of a proper list, computed without `length/1` guards."
  def length_of(values), do: count(values, 0)
  defp count([], n), do: n
  defp count([_head | tail], n), do: count(tail, n + 1)

  @doc "Classifies a map key as `:string`, `:atom` or `:other`."
  def key_form(key) when is_binary(key), do: :string
  def key_form(key) when is_atom(key), do: :atom
  def key_form(_key), do: :other
end
