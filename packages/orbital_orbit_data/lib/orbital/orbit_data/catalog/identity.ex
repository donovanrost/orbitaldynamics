defmodule Orbital.OrbitData.Catalog.Identity do
  @moduledoc "Namespaced catalog identifiers. Provider strings preserve case and leading zeros."
  def namespace?(s), do: is_binary(s) and Regex.match?(~r/\A[A-Z][A-Z0-9_]*\z/, s)

  def validate({"SATCAT", n} = id) when is_integer(n) and n in 0..999_999_999, do: {:ok, id}
  def validate({"SATCAT", _}), do: {:error, :invalid_satcat}

  def validate({"COSPAR", s} = id) do
    if is_binary(s) and Regex.match?(~r/\A[0-9]{4}-[0-9]{3}[A-Z]{1,3}\z/, s),
      do: {:ok, id},
      else: {:error, :invalid_designator}
  end

  def validate({ns, s} = id) do
    if namespace?(ns) and is_binary(s) and String.valid?(s) and String.trim(s) != "",
      do: {:ok, id},
      else: {:error, :invalid_identity}
  end

  def validate(_), do: {:error, :invalid_identity}
  def json({ns, value}), do: %{"namespace" => ns, "value" => value}
end
