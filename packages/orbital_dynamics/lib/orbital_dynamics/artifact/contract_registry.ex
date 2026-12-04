defmodule OrbitalDynamics.Artifact.ContractRegistry do
  @moduledoc """
  Validates an artifact against the contract registered for it.

  Campaign code checks artifacts it receives or derives (candidate refresh
  artifacts, quality gate and readiness reports, Cadence import manifests)
  against the full contract catalogue. The catalogue, `OrbitalDynamics.Contracts`,
  sits a layer above those producers because its contracts depend on them, so
  producers reach it through this behaviour instead of calling it directly.

  The registry is the `:artifact_contract_registry` application environment
  value of `:orbital_dynamics`, `OrbitalDynamics.Contracts` by default (see
  `mix.exs`).
  """

  @doc """
  Validates `artifact` against the contract named by `opts` (`contract:` or
  `schema_contract:`) or inferred from the artifact.
  """
  @callback validate(artifact :: term(), opts :: keyword()) ::
              {:ok, OrbitalDynamics.Artifact.Contract.report()}
              | {:error, OrbitalDynamics.Artifact.Contract.report()}

  @doc "Validates `artifact` with the configured registry."
  def validate(artifact, opts \\ []), do: registry().validate(artifact, opts)

  defp registry, do: Application.fetch_env!(:orbital_dynamics, :artifact_contract_registry)
end
