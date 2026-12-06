defmodule OrbitalDynamics.Governance.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_governance: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.AuthorityContext.ContextSpec,
      OrbitalDynamics.ManeuverReview.RecommendationSpec,
      OrbitalDynamics.ManeuverReview.ReportSpec,
      OrbitalDynamics.Policy.ApprovalRequirementSpec,
      OrbitalDynamics.Policy.PolicyBundleSpec,
      OrbitalDynamics.Policy.PolicyDecisionSpec
    ]
  end
end
