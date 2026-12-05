defmodule OrbitalDynamics.CampaignPlanner.RefreshSourceReports do
  @moduledoc false

  # Freshness and refresh budget reports.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def freshness_reports(mission_state), do: SourceEntries.mission_state(:freshness, mission_state)

  def refresh_budget_reports(mission_state),
    do: SourceEntries.mission_state(:refresh_budget, mission_state)

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
