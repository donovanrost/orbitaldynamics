defmodule OrbitalDynamics.CampaignPlanner.SchemaValidationSourceReports do
  @moduledoc false

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def schema_validation_reports(mission_state),
    do: SourceEntries.mission_state(:schema_validation, mission_state)

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
