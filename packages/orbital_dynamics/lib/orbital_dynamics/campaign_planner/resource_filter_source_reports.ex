defmodule OrbitalDynamics.CampaignPlanner.ResourceFilterSourceReports do
  @moduledoc false

  # Resource filter reports and summaries.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @keys ["source_resource_filter_report", "resource_filter_report"]

  def reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Collection.inherited(mission_state, "mission_state", @keys)
  end

  def prior_plan_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @keys) ++
      Collection.embedded(prior_plan, "prior_plan", @keys)
  end

  def source_reports(mission_state), do: direct(mission_state, "source_resource_filter_report")
  def canonical_reports(mission_state), do: direct(mission_state, "resource_filter_report")
  def source_summaries(mission_state), do: direct(mission_state, "source_resource_filter_summary")
  def canonical_summaries(mission_state), do: direct(mission_state, "resource_filter_summary")

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(mission_state, [
      {"source_resource_filter_report", &source_reports/1},
      {"resource_filter_report", &canonical_reports/1},
      {"source_resource_filter_summary", &source_summaries/1},
      {"resource_filter_summary", &canonical_summaries/1}
    ])
  end

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])
end
