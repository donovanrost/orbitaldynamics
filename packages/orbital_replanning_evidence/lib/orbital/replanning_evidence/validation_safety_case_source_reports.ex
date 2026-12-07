defmodule Orbital.ReplanningEvidence.ValidationSafetyCaseSourceReports do
  @moduledoc false

  alias __MODULE__.PressureRows
  alias Orbital.CampaignEvidence.Families.SourceEntries

  def validation_safety_case_summaries(mission_state),
    do: SourceEntries.mission_state(:validation_safety_case, mission_state)

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
