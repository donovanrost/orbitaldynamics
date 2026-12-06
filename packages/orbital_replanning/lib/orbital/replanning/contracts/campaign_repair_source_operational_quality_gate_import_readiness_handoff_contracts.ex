defmodule Orbital.Replanning.Contracts.CampaignRepairSourceOperationalQualityGateImportReadinessHandoffContracts do
  @moduledoc false

  alias Orbital.Replanning.Contracts.CampaignRepairQualityGateHandoffContracts,
    as: QualityGateHandoffContracts

  @source_field "source_operational_quality_gate_import_readiness_summary"
  @source "campaign_repair.source_operational_quality_gate_import_readiness_summary"

  def validate(issues, artifact) do
    QualityGateHandoffContracts.validate_source(issues, artifact, @source_field, @source)
  end
end
