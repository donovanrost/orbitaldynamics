defmodule OrbitalDynamics.CampaignEvidence.Families.RiskSeverity do
  @moduledoc """
  The status vocabularies the risk stage ranks by: the order in which a family's statuses are
  picked as its headline status, and the values that make a risk row severe. Shared by the
  provenance-derived risk rows and the event indicators.
  """

  @doc "Statuses in the order the first present one is the headline status."
  def priority,
    do: ~w(blocked blocked_by_policy review_blocked_operational_readiness review_required
         review_only operator_review analysis_only)

  @doc "Readiness and quality-gate values that make a row high severity."
  def blocked, do: ~w(blocked blocked_by_policy review_blocked_operational_readiness)

  @doc "Validation and refresh-governance values that make a row high severity."
  def validation_high,
    do: ~w(blocked fail error invalid review_blocked_validation_safety_case)
end
