defmodule OrbitalDynamics.CampaignPlanner.ObservationQualityValues do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues

  def image_quality_score(activity) do
    first_unit_interval_activity_value(activity, [
      "image_quality_score",
      "product_quality_score",
      "quality_score",
      ["quality", "image_quality_score"],
      ["quality", "product_quality_score"],
      ["quality", "score"],
      ["metadata", "image_quality_score"],
      ["metadata", "product_quality_score"],
      ["metadata", "quality_score"]
    ])
  end

  def image_quality_status(activity) do
    first_string_activity_value(activity, [
      "image_quality_status",
      "product_quality_status",
      "quality_status",
      ["quality", "image_quality_status"],
      ["quality", "product_quality_status"],
      ["quality", "status"],
      ["metadata", "image_quality_status"],
      ["metadata", "product_quality_status"],
      ["metadata", "quality_status"]
    ])
  end

  def image_quality_source(activity) do
    first_string_activity_value(activity, [
      "image_quality_source",
      "product_quality_source",
      "quality_source",
      ["quality", "image_quality_source"],
      ["quality", "product_quality_source"],
      ["quality", "source"],
      ["metadata", "image_quality_source"],
      ["metadata", "product_quality_source"],
      ["metadata", "quality_source"]
    ])
  end

  def cloud_cover_fraction(activity) do
    first_unit_interval_activity_value(activity, [
      "cloud_cover_fraction",
      "cloud_fraction",
      "cloud_cover",
      ["quality", "cloud_cover_fraction"],
      ["quality", "cloud_fraction"],
      ["quality", "cloud_cover"],
      ["metadata", "cloud_cover_fraction"],
      ["metadata", "cloud_fraction"],
      ["metadata", "cloud_cover"]
    ])
  end

  def blur_score(activity) do
    first_unit_interval_activity_value(activity, [
      "blur_score",
      "image_blur_score",
      "sharpness_loss_fraction",
      ["quality", "blur_score"],
      ["quality", "image_blur_score"],
      ["quality", "sharpness_loss_fraction"],
      ["metadata", "blur_score"],
      ["metadata", "image_blur_score"],
      ["metadata", "sharpness_loss_fraction"]
    ])
  end

  defp first_unit_interval_activity_value(activity, keys) do
    Enum.find_value(keys, fn key ->
      activity
      |> activity_value(key)
      |> FeedbackNumericValues.unit_interval_number_or_nil()
    end)
  end

  defp first_string_activity_value(activity, keys) do
    Enum.find_value(keys, fn key ->
      case activity |> activity_value(key) |> Encoding.encode_value() do
        value when is_binary(value) and value != "" -> value
        _value -> nil
      end
    end)
  end

  defp activity_value(activity, path) when is_list(path), do: get_in(activity, path)
  defp activity_value(activity, key), do: Map.get(activity, key)
end
