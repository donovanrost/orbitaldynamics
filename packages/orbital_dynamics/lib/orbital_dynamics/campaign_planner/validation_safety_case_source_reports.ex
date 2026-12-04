defmodule OrbitalDynamics.CampaignPlanner.ValidationSafetyCaseSourceReports do
  @moduledoc false

  # Validation safety case summaries.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @keys ["source_validation_safety_case_summary", "validation_safety_case_summary"]

  def validation_safety_case_summaries(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @keys)
  end

  def validation_safety_case_summaries(mission_state, key) when key in @keys,
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @keys, do: {key, &validation_safety_case_summaries(&1, key)})
    )
  end

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
