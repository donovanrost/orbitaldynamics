defmodule Orbital.ReplanningEvidence.ObservationFeedbackEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries

  alias Orbital.{
    ReplanningEvidence.FeedbackNumericValues,
    ReplanningEvidence.OperationalFeedbackSourceMetadata,
    CampaignEvidence.ScalarValues
  }

  def success(
        factors,
        target_ids,
        target_priorities,
        threshold,
        horizon_end_s,
        trust_boundary
      )
      when is_map(factors) do
    factors
    |> Enum.flat_map(fn
      {"default", factor} ->
        if low_feedback_factor?(factor, threshold) do
          Enum.map(
            target_ids,
            &success_event(
              &1,
              factor,
              "default",
              horizon_end_s,
              Map.get(target_priorities, &1),
              trust_boundary
            )
          )
        else
          []
        end

      {target_id, factor} ->
        if target_id in target_ids and low_feedback_factor?(factor, threshold) do
          [
            success_event(
              target_id,
              factor,
              "target",
              horizon_end_s,
              Map.get(target_priorities, target_id),
              trust_boundary
            )
          ]
        else
          []
        end
    end)
    |> Enum.sort_by(&{&1["target_id"], &1["observation_success_factor"]})
  end

  def quality(
        scores,
        statuses,
        sources,
        cloud_cover_fractions,
        blur_scores,
        target_ids,
        target_priorities,
        threshold,
        horizon_end_s,
        trust_boundary
      )
      when is_map(scores) do
    statuses = if is_map(statuses), do: statuses, else: %{}
    sources = if is_map(sources), do: sources, else: %{}
    cloud_cover_fractions = if is_map(cloud_cover_fractions), do: cloud_cover_fractions, else: %{}
    blur_scores = if is_map(blur_scores), do: blur_scores, else: %{}

    [scores, statuses, cloud_cover_fractions, blur_scores]
    |> feedback_event_keys()
    |> Enum.flat_map(fn
      "default" ->
        target_ids
        |> Enum.map(fn target_id ->
          quality_event(
            target_id,
            "default",
            horizon_end_s,
            Map.get(target_priorities, target_id),
            trust_boundary,
            scores,
            statuses,
            sources,
            cloud_cover_fractions,
            blur_scores
          )
        end)
        |> Enum.filter(&low_feedback_factor?(&1["observation_success_factor"], threshold))

      target_id ->
        if target_id in target_ids do
          [
            quality_event(
              target_id,
              "target",
              horizon_end_s,
              Map.get(target_priorities, target_id),
              trust_boundary,
              scores,
              statuses,
              sources,
              cloud_cover_fractions,
              blur_scores
            )
          ]
          |> Enum.filter(&low_feedback_factor?(&1["observation_success_factor"], threshold))
        else
          []
        end
    end)
    |> Enum.sort_by(&{&1["target_id"], &1["image_quality_score"]})
  end

  def quality_factor(score, status, cloud_cover_fraction, blur_score) do
    [
      {"operational_feedback.image_quality_score", score},
      {"operational_feedback.image_quality_status", image_quality_status_feedback_factor(status)},
      {"operational_feedback.cloud_cover_fraction", inverse_quality_factor(cloud_cover_fraction)},
      {"operational_feedback.blur_score", inverse_quality_factor(blur_score)}
    ]
    |> Enum.filter(fn {_source, value} -> is_number(value) end)
    |> Enum.min_by(fn {_source, value} -> value end, fn ->
      {"operational_feedback.image_quality_score", 1.0}
    end)
    |> then(fn {source, factor} -> {clamp_unit_interval(factor), source} end)
  end

  defp feedback_event_keys(feedback_maps) do
    feedback_maps
    |> Enum.flat_map(fn
      %{} = feedback_map -> Map.keys(feedback_map)
      _feedback_map -> []
    end)
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp success_event(
         target_id,
         factor,
         source_scope,
         horizon_end_s,
         priority,
         trust_boundary
       ) do
    %{
      "type" => "observation_success_feedback",
      "target_id" => target_id,
      "observation_success_factor" => factor |> max(0.0) |> min(1.0),
      "feedback_source" => "operational_feedback.observation_success_rate",
      "feedback_scope" => source_scope,
      "priority" => priority,
      "required_observations" => 1,
      "allow_placeholder" => false,
      "starts_at_s" => 0.0,
      "ends_at_s" => horizon_end_s,
      "trust_boundary" =>
        feedback_event_trust_boundary(
          trust_boundary,
          "observation_success_rate",
          target_id || "default"
        )
    }
    |> Encoding.compact_map()
  end

  defp quality_event(
         target_id,
         source_scope,
         horizon_end_s,
         priority,
         trust_boundary,
         scores,
         statuses,
         sources,
         cloud_cover_fractions,
         blur_scores
       ) do
    score = feedback_event_number_value(scores, target_id)
    status = feedback_event_string_value(statuses, target_id)
    cloud_cover_fraction = feedback_event_number_value(cloud_cover_fractions, target_id)
    blur_score = feedback_event_number_value(blur_scores, target_id)

    {factor, feedback_source} =
      quality_factor(score, status, cloud_cover_fraction, blur_score)

    trust_boundary =
      feedback_event_trust_boundary(
        trust_boundary,
        operational_feedback_field_from_source(feedback_source),
        target_id || "default"
      )

    target_id
    |> success_event(
      factor,
      source_scope,
      horizon_end_s,
      priority,
      trust_boundary
    )
    |> Map.put("feedback_source", feedback_source)
    |> put_optional_number("image_quality_score", score)
    |> put_optional_string("image_quality_status", status)
    |> put_optional_string(
      "image_quality_source",
      feedback_event_string_value(sources, target_id)
    )
    |> put_optional_number("cloud_cover_fraction", cloud_cover_fraction)
    |> put_optional_number("blur_score", blur_score)
  end

  defp image_quality_status_feedback_factor(status) when is_binary(status) do
    case normalized_status_token(status) do
      status
      when status in [
             "failed",
             "failure",
             "rejected",
             "unusable",
             "invalid",
             "missing",
             "not_usable",
             "no_image",
             "clouded_out"
           ] ->
        0.0

      status when status in ["poor", "degraded", "marginal", "partial"] ->
        0.5

      _status ->
        nil
    end
  end

  defp image_quality_status_feedback_factor(_status), do: nil

  defp inverse_quality_factor(value) when is_number(value),
    do: 1.0 - clamp_unit_interval(value)

  defp inverse_quality_factor(_value), do: nil

  defp feedback_event_number_value(values, target_id) do
    Enum.find_value([target_id, "default"], fn key ->
      case Map.get(values, key) do
        value when is_number(value) -> value
        _value -> nil
      end
    end)
  end

  defp feedback_event_string_value(values, target_id) do
    Enum.find_value([target_id, "default"], fn key ->
      case Encoding.encode_value(Map.get(values, key)) do
        value when is_binary(value) and value != "" -> value
        _value -> nil
      end
    end)
  end

  defp low_feedback_factor?(factor, threshold)
       when is_number(factor) and is_number(threshold),
       do: factor < threshold

  defp low_feedback_factor?(_factor, _threshold), do: false

  defp normalized_status_token(status) do
    ScalarValues.normalized_status_token(status)
  end

  defp operational_feedback_field_from_source(source) do
    OperationalFeedbackSourceMetadata.field_from_source(source)
  end

  defp clamp_unit_interval(value) do
    FeedbackNumericValues.clamp_unit_interval(value)
  end

  defp feedback_event_trust_boundary(trust_boundary, field, key) do
    TrustBoundaries.event_boundary(trust_boundary, field, key)
  end

  defp put_optional_number(map, _field, value) when not is_number(value), do: map
  defp put_optional_number(map, field, value), do: Map.put(map, field, value)

  defp put_optional_string(map, _field, value) when value in [nil, ""], do: map
  defp put_optional_string(map, field, value), do: Map.put(map, field, value)
end
