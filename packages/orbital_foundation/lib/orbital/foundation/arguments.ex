defmodule Orbital.Foundation.Arguments do
  @moduledoc """
  Guards for caller-supplied numeric, identifier, vector and map arguments.

  Each guard returns the normalized value or raises `ArgumentError` naming the
  offending argument.
  """

  alias Orbital.Artifact.StableIdValidation

  @safe_number_limit 1.0e15
  @max_float 1.7976931348623157e308

  @doc """
  True for integers and finite floats whose magnitude is at most `1.0e15`.

  NaN, infinities and the non-number terms are rejected.
  """
  @spec finite_number?(term()) :: boolean()
  def finite_number?(value) when is_integer(value), do: abs(value) <= @safe_number_limit

  def finite_number?(value) when is_float(value) do
    value == value and value - value == 0.0 and abs(value) <= @safe_number_limit
  end

  def finite_number?(_value), do: false

  @doc """
  True for every integer and every float representable as a finite double.

  Wider than `finite_number?/1`: no `1.0e15` magnitude cap on floats.
  """
  @spec representable_number?(term()) :: boolean()
  def representable_number?(value) when is_integer(value), do: true

  def representable_number?(value) when is_float(value),
    do: value == value and value <= @max_float and value >= -@max_float

  def representable_number?(_value), do: false

  def number!(value, label, lower, upper) do
    unless is_number(value) and value >= lower and value <= upper do
      raise ArgumentError, "#{label} must be a finite number in [#{lower}, #{upper}]"
    end

    value * 1.0
  end

  def positive!(value, label) do
    value = number!(value, label, 0, 1.0e15)
    if value == 0, do: raise(ArgumentError, "#{label} must be positive")
    value
  end

  def id!(value) do
    unless is_binary(value) and byte_size(value) <= 256 and StableIdValidation.valid?(value) do
      raise ArgumentError, "mission identifiers must be stable ID strings"
    end

    value
  end

  def vector!([x, y, z], label), do: vector!({x, y, z}, label)

  def vector!({x, y, z}, label) do
    {number!(x, label, -1.0e15, 1.0e15), number!(y, label, -1.0e15, 1.0e15),
     number!(z, label, -1.0e15, 1.0e15)}
  end

  def vector!(_value, label), do: raise(ArgumentError, "#{label} must have three components")

  def unit!(value, label) do
    vector = vector!(value, label)
    norm = Orbital.Foundation.Vector3.norm(vector)
    if norm < 1.0e-12, do: raise(ArgumentError, "#{label} must be nonzero")
    Orbital.Foundation.Vector3.scale(vector, 1.0 / norm)
  end

  def budgets!(budgets) when is_map(budgets) do
    Map.new(budgets, fn {key, value} ->
      {id!(key), number!(value, key, 0, 1.0e15)}
    end)
  end

  def budgets!(_budgets), do: raise(ArgumentError, "resource budgets/costs must be maps")

  @doc "Requires `map` to have exactly `fields` as keys."
  def fields!(map, fields, label) when is_map(map) do
    unless Enum.sort(Map.keys(map)) == Enum.sort(fields),
      do: raise(ArgumentError, "#{label} requires exactly #{inspect(fields)}")

    map
  end
end
