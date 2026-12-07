defmodule Orbital.Studies.Validation.RuntimeObservations do
  @moduledoc """
  Observations of the few artifact contracts whose reference fixtures check values computed by
  runtime domain code (content identities, derived validation status). They cannot be declared
  as paths in `orbital_evidence` (a dev/test-only package without those dependencies), so they
  stay with the tests of the package that owns the code.
  """

  alias Orbital.Studies.Validation.RuntimeObservations

  @builders %{
    "authority_context.v1" => Orbital.Governance.Validation.RuntimeObservations.AuthorityContext,
    "downlink_link_budget.v1" => Orbital.Link.Validation.RuntimeObservations.DownlinkLinkBudget,
    "local_search_optimization_certificate.v1" =>
      Orbital.Optimization.Validation.RuntimeObservations.LocalSearchOptimizationCertificate,
    "resource_state_trace.v1" =>
      Orbital.Resources.Validation.RuntimeObservations.ResourceStateTrace
  }

  @doc "Contracts observed here instead of by `Orbital.Evidence.Observations`."
  def contracts, do: Map.keys(@builders)

  @doc "Builds the observations of `artifact` under one of `contracts/0`."
  def build(contract, artifact) do
    Map.fetch!(@builders, contract).build(artifact)
  end
end
