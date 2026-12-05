defmodule OrbitalDynamics.CampaignPlanner.ProviderCounterofferSourceReports do
  @moduledoc false

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def reports(mission_state),
    do: SourceEntries.mission_state(:provider_counteroffer, mission_state)

  def plan_impact_summaries(mission_state),
    do: SourceEntries.mission_state(:provider_counteroffer_plan_impact, mission_state)

  def import_readiness_summaries(mission_state),
    do: SourceEntries.mission_state(:provider_counteroffer_import_readiness, mission_state)

  def pressure_sources(mission_state) do
    reports(mission_state) ++
      plan_impact_summaries(mission_state) ++ import_readiness_summaries(mission_state)
  end

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
