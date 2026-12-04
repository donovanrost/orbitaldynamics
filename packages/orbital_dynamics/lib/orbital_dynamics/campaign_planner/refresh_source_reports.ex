defmodule OrbitalDynamics.CampaignPlanner.RefreshSourceReports do
  @moduledoc false

  # Freshness and refresh budget reports. Result artifacts are read from the
  # mission state as given (a nil mission state raises, atom keys are not
  # found).

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @freshness_keys ["source_freshness_report", "freshness_report"]
  @refresh_budget_keys ["source_refresh_budget_report", "refresh_budget_report"]

  def freshness_reports(mission_state), do: reports(mission_state, @freshness_keys)
  def refresh_budget_reports(mission_state), do: reports(mission_state, @refresh_budget_keys)

  def refresh_reports(mission_state, key)
      when key in @freshness_keys or key in @refresh_budget_keys,
      do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @freshness_keys ++ @refresh_budget_keys, do: {key, &refresh_reports(&1, key)})
    )
  end

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)

  defp reports(mission_state, keys) do
    Collection.direct(Collection.stringified(mission_state), "mission_state", keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", keys)
  end
end
