defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationQualityFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationQualityMetricFields

  def image_quality_score(row) do
    TimelineDiffObservationQualityMetricFields.image_quality_score(row)
  end

  def cloud_cover_fraction(row) do
    TimelineDiffObservationQualityMetricFields.cloud_cover_fraction(row)
  end

  def blur_score(row) do
    TimelineDiffObservationQualityMetricFields.blur_score(row)
  end

  def image_quality_status(row) do
    TimelineDiffFieldValues.first_string(row, [
      "image_quality_status",
      "replacement_image_quality_status",
      "replacement_product_quality_status",
      "replacement_quality_status",
      ["replacement_activity_context", "image_quality_status"],
      ["replacement_activity_context", "product_quality_status"],
      ["replacement_activity_context", "quality_status"],
      ["replacement_activity_context", "quality", "status"],
      "source_image_quality_status",
      "source_product_quality_status",
      "source_quality_status",
      ["source_activity_context", "image_quality_status"],
      ["source_activity_context", "product_quality_status"],
      ["source_activity_context", "quality_status"],
      ["source_activity_context", "quality", "status"]
    ])
  end

  def image_quality_source(row) do
    TimelineDiffFieldValues.first_string(row, [
      "image_quality_source",
      "replacement_image_quality_source",
      "replacement_product_quality_source",
      "replacement_quality_source",
      ["replacement_activity_context", "image_quality_source"],
      ["replacement_activity_context", "product_quality_source"],
      ["replacement_activity_context", "quality_source"],
      ["replacement_activity_context", "quality", "source"],
      "source_image_quality_source",
      "source_product_quality_source",
      "source_quality_source",
      ["source_activity_context", "image_quality_source"],
      ["source_activity_context", "product_quality_source"],
      ["source_activity_context", "quality_source"],
      ["source_activity_context", "quality", "source"]
    ])
  end
end
