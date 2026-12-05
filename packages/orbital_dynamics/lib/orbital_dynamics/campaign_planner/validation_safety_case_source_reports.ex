defmodule OrbitalDynamics.CampaignPlanner.ValidationSafetyCaseSourceReports do
  @moduledoc false

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def validation_safety_case_summaries(mission_state),
    do: SourceEntries.mission_state(:validation_safety_case, mission_state)

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
