defmodule OrbitalDynamics.Contracts.CampaignRepairSourceOperationalReadinessGateHandoffContracts do
  @moduledoc false

  alias OrbitalDynamics.Contracts.CampaignRepairSourceOperationalImportEligibilityHandoffContracts,
    as: ReadinessSummaryHandoffContracts

  @source_field "source_operational_readiness_gate_summary"
  @source "campaign_repair.source_operational_readiness_gate_summary"

  def validate(issues, artifact) do
    ReadinessSummaryHandoffContracts.validate_source(issues, artifact, @source_field, @source)
  end
end
