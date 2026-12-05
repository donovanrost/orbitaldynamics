defmodule OrbitalDynamics.Propagators.ImplementationKey do
  @moduledoc false

  alias OrbitalDynamics.Artifact.{Identifier, StableIdValidation}

  def pattern, do: StableIdValidation.pattern()

  def valid?(value), do: StableIdValidation.valid?(value)

  def normalize(module) when is_atom(module) and not is_nil(module) do
    if Identifier.declared?(module), do: normalize(module.id()), else: :error
  end

  def normalize(value) when is_binary(value) do
    if valid?(value), do: {:ok, value}, else: :error
  end

  def normalize(_value), do: :error
end
