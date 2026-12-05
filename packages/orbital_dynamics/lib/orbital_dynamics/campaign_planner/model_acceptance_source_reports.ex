defmodule OrbitalDynamics.CampaignPlanner.ModelAcceptanceSourceReports do
  @moduledoc false

  # Model acceptance reports.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def model_acceptance_reports(mission_state),
    do: SourceEntries.mission_state(:model_acceptance, mission_state)

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
