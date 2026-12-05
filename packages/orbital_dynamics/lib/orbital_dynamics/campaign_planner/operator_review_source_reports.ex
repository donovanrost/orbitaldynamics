defmodule OrbitalDynamics.CampaignPlanner.OperatorReviewSourceReports do
  @moduledoc false

  alias __MODULE__.{Rows, SourceMetadata}
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def operator_review_packages(mission_state),
    do: SourceEntries.mission_state(:operator_review_package, mission_state)

  def prior_plan_operator_review_packages(prior_plan),
    do: SourceEntries.prior_plan(:operator_review_package, prior_plan)

  defdelegate pressure_rows_with_source(packages_with_sources), to: Rows
  defdelegate rows(packages_with_sources), to: Rows
  defdelegate all_operational_feedback_rows(packages_with_sources), to: Rows
  defdelegate operational_feedback_rows(packages_with_sources), to: Rows
  defdelegate source_operational_feedback_metadata(packages_with_sources), to: SourceMetadata

  defdelegate source_metadata_from_packages(packages_with_sources, source_report_contract),
    to: SourceMetadata
end
