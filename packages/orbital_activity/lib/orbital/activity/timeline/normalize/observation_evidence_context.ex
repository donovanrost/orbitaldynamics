defmodule Orbital.Activity.Timeline.Normalize.ObservationEvidenceContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  @inputs ~w(
    blur_score cloud_cover cloud_cover_fraction cloud_fraction eclipse_overlap_fraction
    eclipse_overlap_s image_blur_score image_quality_score image_quality_source
    image_quality_status lighting_condition lighting_condition_detail lighting_condition_model
    lighting_confidence lighting_confidence_label lighting_detail lighting_detail_model
    lighting_detail_source lighting_model lighting_status product_quality_score
    product_quality_source product_quality_status quality_score quality_source quality_status
    sharpness_loss_fraction
  ) |> Map.from_keys(true)

  def quality(activity) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project_quality(activity),
      else: %{}
  end

  defp project_quality(activity) do
    %{
      "image_quality_score" =>
        first_number(activity, ["image_quality_score", "product_quality_score", "quality_score"]),
      "image_quality_status" =>
        first_scalar_string(activity, [
          "image_quality_status",
          "product_quality_status",
          "quality_status"
        ]),
      "image_quality_source" =>
        first_scalar_string(activity, [
          "image_quality_source",
          "product_quality_source",
          "quality_source"
        ]),
      "cloud_cover_fraction" =>
        first_number(activity, ["cloud_cover_fraction", "cloud_fraction", "cloud_cover"]),
      "blur_score" =>
        first_number(activity, ["blur_score", "image_blur_score", "sharpness_loss_fraction"])
    }
    |> Encoding.compact_map()
  end

  def lighting(activity) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project_lighting(activity),
      else: %{}
  end

  defp project_lighting(activity) do
    %{
      "eclipse_overlap_fraction" => first_number(activity, ["eclipse_overlap_fraction"]),
      "eclipse_overlap_s" => first_number(activity, ["eclipse_overlap_s"]),
      "lighting_condition" =>
        first_scalar_string(activity, ["lighting_condition", "lighting_status"]),
      "lighting_condition_detail" =>
        first_scalar_string(activity, ["lighting_condition_detail", "lighting_detail"]),
      "lighting_condition_model" =>
        first_scalar_string(activity, ["lighting_condition_model", "lighting_model"]),
      "lighting_detail_model" =>
        first_scalar_string(activity, ["lighting_detail_model", "lighting_detail_source"]),
      "lighting_confidence" =>
        first_number_or_scalar(activity, ["lighting_confidence", "lighting_confidence_label"])
    }
    |> Encoding.compact_map()
  end

  defp first_scalar_string(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_scalar_string(activity, keys)
  end

  defp first_number(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_number(
      activity,
      keys
    )
  end

  defp first_number_or_scalar(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_number_or_scalar(
      activity,
      keys
    )
  end
end
