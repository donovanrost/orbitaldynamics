defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityAssessment
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityDataRateFields

  def link_quality_gap?(row) do
    TimelineDiffLinkQualityAssessment.link_quality_gap?(row)
  end

  def link_quality_reasons(row) do
    TimelineDiffLinkQualityAssessment.link_quality_reasons(row)
  end

  def link_profile_mismatch_fields(row) do
    TimelineDiffLinkQualityAssessment.link_profile_mismatch_fields(row)
  end

  def link_profile_value(row, field) do
    realized_link_profile_value(row, field) ||
      planned_link_profile_value(row, field)
  end

  def planned_link_profile_value(row, field) do
    TimelineDiffFieldValues.first_string(row, [
      "planned_#{field}",
      "source_planned_#{field}",
      "source_#{field}",
      ["source_activity_context", "planned_#{field}"],
      ["source_activity_context", field],
      ["source_activity_context", "link", field],
      ["source_activity_context", "communications", field],
      ["source_activity_context", "throughput_model", field]
    ])
  end

  def realized_link_profile_value(row, field) do
    TimelineDiffFieldValues.first_string(row, [
      "realized_#{field}",
      "replacement_realized_#{field}",
      "replacement_#{field}",
      ["replacement_activity_context", "realized_#{field}"],
      ["replacement_activity_context", field],
      ["replacement_activity_context", "link", field],
      ["replacement_activity_context", "communications", field],
      ["replacement_activity_context", "throughput_model", field]
    ])
  end

  def link_profile_match_status(row, field) do
    TimelineDiffFieldValues.match_status(
      planned_link_profile_value(row, field),
      realized_link_profile_value(row, field)
    )
  end

  def planned_data_rate_mbps(row) do
    TimelineDiffLinkQualityDataRateFields.planned_data_rate_mbps(row)
  end

  def realized_data_rate_mbps(row) do
    TimelineDiffLinkQualityDataRateFields.realized_data_rate_mbps(row)
  end

  def link_profile_data_rate_mbps(row) do
    TimelineDiffLinkQualityDataRateFields.link_profile_data_rate_mbps(row)
  end

  def data_rate_delta_mbps(row) do
    TimelineDiffLinkQualityDataRateFields.data_rate_delta_mbps(row)
  end

  def data_rate_match_status(row) do
    TimelineDiffLinkQualityDataRateFields.data_rate_match_status(row)
  end
end
