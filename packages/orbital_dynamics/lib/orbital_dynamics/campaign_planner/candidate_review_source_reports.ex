defmodule OrbitalDynamics.CampaignPlanner.CandidateReviewSourceReports do
  @moduledoc false

  # Candidate diff and candidate rejection reports. Result artifacts are read
  # from the mission state as given; a source report input with no direct
  # report falls back to the key-stringified mission state's result
  # artifacts.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @diff_keys ["source_candidate_diff_report", "candidate_diff_report"]
  @rejection_keys ["source_candidate_rejection_report", "candidate_rejection_report"]

  def candidate_diff_reports(mission_state), do: reports(mission_state, @diff_keys)
  def candidate_rejection_reports(mission_state), do: reports(mission_state, @rejection_keys)

  def candidate_diff_pressure_rows(reports),
    do: PressureRows.candidate_diff_pressure_rows(reports)

  def candidate_rejection_pressure_rows(reports),
    do: PressureRows.candidate_rejection_pressure_rows(reports)

  def candidate_diff_replacement_rows(report),
    do: PressureRows.candidate_diff_replacement_rows(report)

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(mission_state, [
      {"source_candidate_diff_report", &source_input(&1, @diff_keys)},
      {"candidate_diff_report", &direct(&1, "candidate_diff_report")},
      {"source_candidate_rejection_report", &source_input(&1, @rejection_keys)},
      {"candidate_rejection_report", &direct(&1, "candidate_rejection_report")}
    ])
  end

  defp reports(mission_state, keys) do
    Collection.direct(Collection.stringified(mission_state), "mission_state", keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", keys)
  end

  defp source_input(mission_state, [source_key | _keys] = keys) do
    mission_state
    |> direct(source_key)
    |> Collection.or_else(fn ->
      Collection.embedded(Collection.stringify(mission_state), "mission_state", keys)
    end)
  end

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])
end
