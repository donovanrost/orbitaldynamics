defmodule OrbitalDynamics.CampaignPlanner.ProviderCounterofferSourceReports do
  @moduledoc false

  # Provider counteroffer reports and their plan impact, import readiness and
  # review summaries. Result artifacts are read from the mission state as
  # given, also by the source report input's fallback.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @report_keys ["source_provider_counteroffer_report", "provider_counteroffer_report"]
  @plan_impact_keys [
    "source_provider_counteroffer_plan_impact_summary",
    "provider_counteroffer_plan_impact_summary"
  ]
  @import_readiness_keys [
    "source_provider_counteroffer_import_readiness_summary",
    "provider_counteroffer_import_readiness_summary"
  ]
  @review_keys [
    "source_provider_counteroffer_review_summary",
    "provider_counteroffer_review_summary"
  ]

  def reports(mission_state), do: reports(mission_state, @report_keys)
  def source_reports(mission_state), do: direct(mission_state, hd(@report_keys))

  def source_reports_with_result_artifact_fallback(mission_state) do
    mission_state
    |> source_reports()
    |> Collection.or_else(fn ->
      Collection.embedded(mission_state, "mission_state", @report_keys)
    end)
  end

  def canonical_reports(mission_state), do: direct(mission_state, "provider_counteroffer_report")
  def plan_impact_summaries(mission_state), do: reports(mission_state, @plan_impact_keys)

  def source_plan_impact_summaries(mission_state),
    do: direct(mission_state, "source_provider_counteroffer_plan_impact_summary")

  def canonical_plan_impact_summaries(mission_state),
    do: direct(mission_state, "provider_counteroffer_plan_impact_summary")

  def import_readiness_summaries(mission_state),
    do: reports(mission_state, @import_readiness_keys)

  def source_import_readiness_summaries(mission_state),
    do: direct(mission_state, "source_provider_counteroffer_import_readiness_summary")

  def canonical_import_readiness_summaries(mission_state),
    do: direct(mission_state, "provider_counteroffer_import_readiness_summary")

  def pressure_sources(mission_state) do
    reports(mission_state) ++
      plan_impact_summaries(mission_state) ++ import_readiness_summaries(mission_state)
  end

  def review_summary(mission_state, key) do
    if key in @review_keys, do: direct(mission_state, key), else: []
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      [
        {"source_provider_counteroffer_report", &source_reports_with_result_artifact_fallback/1},
        {"provider_counteroffer_report", &canonical_reports/1}
      ] ++
        for(key <- @review_keys, do: {key, &review_summary(&1, key)}) ++
        [
          {"source_provider_counteroffer_import_readiness_summary",
           &source_import_readiness_summaries/1},
          {"provider_counteroffer_import_readiness_summary",
           &canonical_import_readiness_summaries/1},
          {"source_provider_counteroffer_plan_impact_summary", &source_plan_impact_summaries/1},
          {"provider_counteroffer_plan_impact_summary", &canonical_plan_impact_summaries/1}
        ]
    )
  end

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)

  defp reports(mission_state, keys) do
    Collection.direct(Collection.stringified(mission_state), "mission_state", keys) ++
      Collection.embedded(mission_state, "mission_state", keys)
  end

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])
end
