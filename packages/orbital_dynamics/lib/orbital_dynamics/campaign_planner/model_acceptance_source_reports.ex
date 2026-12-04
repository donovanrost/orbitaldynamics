defmodule OrbitalDynamics.CampaignPlanner.ModelAcceptanceSourceReports do
  @moduledoc false

  # Model acceptance reports.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @keys ["source_model_acceptance_report", "model_acceptance_report"]

  def model_acceptance_reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @keys)
  end

  def model_acceptance_reports(mission_state, key) when key in @keys,
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @keys, do: {key, &model_acceptance_reports(&1, key)})
    )
  end

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
