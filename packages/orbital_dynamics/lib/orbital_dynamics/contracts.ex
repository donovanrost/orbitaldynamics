defmodule OrbitalDynamics.Contracts do
  @moduledoc """
  The executable artifact contract catalogue.

  Each contract module implements `OrbitalDynamics.Artifact.Contract`.
  `OrbitalDynamics.Contracts.RegistryCatalog` lists them; this module looks up a
  contract by name, or infers it from a loosely identified artifact, and
  validates. `OrbitalDynamics.Schema` builds JSON Schema export and lint on top
  of this catalogue.

  Code that produces an artifact and knows its contract module should call
  `OrbitalDynamics.Artifact.Contract.validate/3` with that module directly.
  """

  @behaviour OrbitalDynamics.Artifact.ContractRegistry

  alias OrbitalDynamics.Artifact.Contract
  alias OrbitalDynamics.Contracts.{Inference, RegistryCatalog}

  @doc "Returns every contract specification, keyed by contract name."
  def contracts, do: RegistryCatalog.contracts()

  @doc "Fetches one contract specification by name."
  def contract(name) when is_binary(name), do: Map.fetch(RegistryCatalog.contracts(), name)

  @doc """
  Validates an artifact against the requested or inferred contract.

  Accepts the options of `OrbitalDynamics.Artifact.Contract.run/4`. Returns
  `{:ok, report}` when the artifact satisfies the contract and `{:error, report}`
  otherwise.
  """
  @impl OrbitalDynamics.Artifact.ContractRegistry
  def validate(artifact, opts \\ []) do
    Contract.run(
      artifact,
      opts,
      &RegistryCatalog.fetch/1,
      &Inference.resolve(&1, &2, RegistryCatalog.contracts())
    )
  end
end
