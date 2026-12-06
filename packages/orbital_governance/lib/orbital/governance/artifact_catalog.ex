defmodule Orbital.Governance.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_governance: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Governance.AuthorityContext.ContextSpec,
      Orbital.Governance.ManeuverReview.RecommendationSpec,
      Orbital.Governance.ManeuverReview.ReportSpec,
      Orbital.Governance.Policy.ApprovalRequirementSpec,
      Orbital.Governance.Policy.PolicyBundleSpec,
      Orbital.Governance.Policy.PolicyDecisionSpec
    ]
  end
end
