defmodule Orbital.ReplanningEvidence.TimelineDiffObservation.Fields do
  @moduledoc """
  Observation lighting, pointing, attitude, priority and quality field readers for timeline-diff rows.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.FeedbackNumericValues
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.TimelineDiffFields

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.FeedbackEvents,
    as: TimelineDiffObservationFeedbackEvents

  def observation_lighting_factor(row) do
    overlap_fraction = eclipse_overlap_fraction(row)

    factor =
      cond do
        is_number(overlap_fraction) and overlap_fraction > 0.0 ->
          1.0 - FeedbackNumericValues.clamp_unit_interval(overlap_fraction)

        ScalarValues.positive_number?(eclipse_overlap_s(row)) ->
          lighting_condition_factor(realized_lighting_condition(row)) ||
            lighting_condition_factor(lighting_condition_detail(row)) ||
            0.5

        factor = lighting_condition_factor(realized_lighting_condition(row)) ->
          factor

        factor = lighting_condition_factor(lighting_condition_detail(row)) ->
          factor

        true ->
          1.0
      end

    FeedbackNumericValues.clamp_unit_interval(factor)
  end

  def observation_lighting_evidence?(row) do
    is_number(eclipse_overlap_fraction(row)) or
      is_number(eclipse_overlap_s(row)) or
      realized_lighting_condition(row) not in [nil, ""] or
      lighting_condition_detail(row) not in [nil, ""]
  end

  def observation_lighting_reasons(row) do
    overlap_fraction = eclipse_overlap_fraction(row)
    overlap_s = eclipse_overlap_s(row)
    realized_condition = realized_lighting_condition(row)
    detail = lighting_condition_detail(row)

    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_observation_lighting")
    |> maybe_append_reason(
      lighting_condition_match_status(row) == "mismatch",
      "lighting_condition_mismatch"
    )
    |> maybe_append_reason(
      is_number(overlap_fraction) and overlap_fraction > 0.0,
      "eclipse_overlap_fraction_positive"
    )
    |> maybe_append_reason(
      ScalarValues.positive_number?(overlap_s),
      "eclipse_overlap_duration_positive"
    )
    |> maybe_append_reason(
      lighting_condition_factor(realized_condition) not in [nil, 1.0],
      "lighting_condition_#{realized_condition}"
    )
    |> maybe_append_reason(
      lighting_condition_factor(detail) not in [nil, 1.0],
      "lighting_detail_#{detail}"
    )
    |> Enum.reverse()
  end

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, _condition, _reason), do: reasons

  def lighting_condition_match_status(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "lighting_condition_match_status",
        "replacement_lighting_condition_match_status",
        ["replacement_activity_context", "lighting_condition_match_status"],
        "source_lighting_condition_match_status",
        ["source_activity_context", "lighting_condition_match_status"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def planned_lighting_condition(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "planned_lighting_condition",
        "source_lighting_condition",
        ["source_activity_context", "lighting_condition"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def realized_lighting_condition(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "realized_lighting_condition",
        "replacement_lighting_condition",
        ["replacement_activity_context", "realized_lighting_condition"],
        ["replacement_activity_context", "lighting_condition"],
        "lighting_condition",
        "replacement_realized_lighting_condition"
      ])

    ScalarValues.normalized_status_token(status)
  end

  def lighting_condition_detail(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "lighting_condition_detail",
        "realized_lighting_condition_detail",
        "replacement_lighting_condition_detail",
        ["replacement_activity_context", "realized_lighting_condition_detail"],
        ["replacement_activity_context", "lighting_condition_detail"],
        "source_lighting_condition_detail",
        ["source_activity_context", "lighting_condition_detail"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def lighting_condition_model(row) do
    TimelineDiffFields.first_string(row, [
      "lighting_condition_model",
      "realized_lighting_condition_model",
      "replacement_lighting_condition_model",
      ["replacement_activity_context", "lighting_condition_model"],
      "source_lighting_condition_model",
      ["source_activity_context", "lighting_condition_model"]
    ])
  end

  def lighting_detail_model(row) do
    TimelineDiffFields.first_string(row, [
      "lighting_detail_model",
      "realized_lighting_detail_model",
      "replacement_lighting_detail_model",
      ["replacement_activity_context", "lighting_detail_model"],
      "source_lighting_detail_model",
      ["source_activity_context", "lighting_detail_model"]
    ])
  end

  def lighting_confidence(row) do
    TimelineDiffFields.first_string(row, [
      "lighting_confidence",
      "realized_lighting_confidence",
      "replacement_lighting_confidence",
      ["replacement_activity_context", "lighting_confidence"],
      "source_lighting_confidence",
      ["source_activity_context", "lighting_confidence"]
    ])
  end

  defp lighting_condition_factor(status) when is_binary(status) do
    case ScalarValues.normalized_status_token(status) do
      status when status in ["eclipsed", "full_eclipse", "umbra", "dark", "unlit"] ->
        0.0

      "mostly_eclipsed" ->
        0.25

      status when status in ["penumbra", "partial_eclipse", "partial", "mixed_lighting"] ->
        0.5

      _status ->
        nil
    end
  end

  defp lighting_condition_factor(_status), do: nil

  def eclipse_overlap_fraction(row) do
    TimelineDiffFields.first_number(row, [
      "realized_eclipse_overlap_fraction",
      "replacement_realized_eclipse_overlap_fraction",
      ["replacement_activity_context", "realized_eclipse_overlap_fraction"],
      ["replacement_activity_context", "eclipse_overlap_fraction"],
      "eclipse_overlap_fraction",
      "replacement_eclipse_overlap_fraction",
      "source_realized_eclipse_overlap_fraction",
      ["source_activity_context", "realized_eclipse_overlap_fraction"],
      ["source_activity_context", "eclipse_overlap_fraction"]
    ])
  end

  def eclipse_overlap_s(row) do
    TimelineDiffFields.first_number(row, [
      "realized_eclipse_overlap_s",
      "replacement_realized_eclipse_overlap_s",
      ["replacement_activity_context", "realized_eclipse_overlap_s"],
      ["replacement_activity_context", "eclipse_overlap_s"],
      "eclipse_overlap_s",
      "replacement_eclipse_overlap_s",
      "source_realized_eclipse_overlap_s",
      ["source_activity_context", "realized_eclipse_overlap_s"],
      ["source_activity_context", "eclipse_overlap_s"]
    ])
  end

  def feedback_target_id(row) do
    [
      planned_pointing_target_id(row),
      planned_attitude_target_id(row),
      row["planned_target_id"],
      row["source_target_id"],
      get_in(row, ["source_activity_context", "target_id"]),
      TimelineDiffObservationFeedbackEvents.target_id(row)
    ]
    |> Enum.find(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  def pointing_assessment_factor(row) do
    cond do
      pointing_mismatch?(row) ->
        0.0

      failure?(pointing_status(row)) or
          failure?(attitude_status(row)) ->
        0.0

      degraded?(pointing_status(row)) or
          degraded?(attitude_status(row)) ->
        0.5

      true ->
        1.0
    end
  end

  def reasons(row) do
    pointing_status = pointing_status(row)
    attitude_status = attitude_status(row)

    []
    |> maybe_append_reason(true, "timeline_diff_changed_activity")
    |> maybe_append_reason(true, "timeline_diff_changed_observation_pointing")
    |> maybe_append_reason(
      match_status(row, "pointing_target_match_status") == "mismatch",
      "pointing_target_mismatch"
    )
    |> maybe_append_reason(
      match_status(row, "pointing_mode_match_status") == "mismatch",
      "pointing_mode_mismatch"
    )
    |> maybe_append_reason(
      match_status(row, "attitude_target_match_status") == "mismatch",
      "attitude_target_mismatch"
    )
    |> maybe_append_reason(
      match_status(row, "attitude_mode_match_status") == "mismatch",
      "attitude_mode_mismatch"
    )
    |> maybe_append_reason(
      failure?(pointing_status) or degraded?(pointing_status),
      "pointing_status_#{pointing_status}"
    )
    |> maybe_append_reason(
      failure?(attitude_status) or degraded?(attitude_status),
      "attitude_status_#{attitude_status}"
    )
    |> Enum.reverse()
  end

  defp pointing_mismatch?(row) do
    Enum.any?(
      [
        match_status(row, "pointing_target_match_status"),
        match_status(row, "pointing_mode_match_status"),
        match_status(row, "attitude_target_match_status"),
        match_status(row, "attitude_mode_match_status")
      ],
      &(&1 == "mismatch")
    )
  end

  def match_status(row, field) do
    status =
      TimelineDiffFields.first_string(row, [
        field,
        "replacement_#{field}",
        ["replacement_activity_context", field],
        "source_#{field}",
        ["source_activity_context", field]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def planned_pointing_target_id(row) do
    TimelineDiffFields.first_string(row, [
      "planned_pointing_target_id",
      "source_pointing_target_id",
      ["source_activity_context", "pointing_target_id"],
      ["source_activity_context", "pointing_target", "id"],
      ["source_activity_context", "pointing_target", "target_id"]
    ])
  end

  def realized_pointing_target_id(row) do
    TimelineDiffFields.first_string(row, [
      "realized_pointing_target_id",
      "replacement_pointing_target_id",
      ["replacement_activity_context", "pointing_target_id"],
      ["replacement_activity_context", "pointing_target", "id"],
      ["replacement_activity_context", "pointing_target", "target_id"]
    ])
  end

  def planned_pointing_mode(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "planned_pointing_mode",
        "source_pointing_mode",
        ["source_activity_context", "pointing_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def realized_pointing_mode(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "realized_pointing_mode",
        "replacement_pointing_mode",
        ["replacement_activity_context", "pointing_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def pointing_status(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "realized_pointing_status",
        "replacement_realized_pointing_status",
        ["replacement_activity_context", "realized_pointing_status"],
        ["replacement_activity_context", "pointing_status"],
        "pointing_status",
        "replacement_pointing_status",
        "source_realized_pointing_status",
        ["source_activity_context", "realized_pointing_status"],
        ["source_activity_context", "pointing_status"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def pointing_error_deg(row) do
    TimelineDiffFields.first_number(row, [
      "realized_pointing_error_deg",
      "replacement_realized_pointing_error_deg",
      ["replacement_activity_context", "realized_pointing_error_deg"],
      ["replacement_activity_context", "pointing_error_deg"],
      "pointing_error_deg",
      "replacement_pointing_error_deg",
      "source_realized_pointing_error_deg",
      ["source_activity_context", "realized_pointing_error_deg"],
      ["source_activity_context", "pointing_error_deg"]
    ])
  end

  def pointing_model(row) do
    TimelineDiffFields.first_string(row, [
      "pointing_model",
      "realized_pointing_model",
      "replacement_pointing_model",
      ["replacement_activity_context", "pointing_model"],
      "source_pointing_model",
      ["source_activity_context", "pointing_model"]
    ])
  end

  def pointing_source(row) do
    TimelineDiffFields.first_string(row, [
      "pointing_source",
      "realized_pointing_source",
      "replacement_pointing_source",
      ["replacement_activity_context", "pointing_source"],
      "source_pointing_source",
      ["source_activity_context", "pointing_source"]
    ])
  end

  defp failure?(status) when is_binary(status) do
    status in [
      "failed",
      "failure",
      "invalid",
      "lost",
      "lost_track",
      "no_solution",
      "off_target",
      "out_of_tolerance",
      "outside_tolerance",
      "target_mismatch",
      "unusable"
    ]
  end

  defp failure?(_status), do: false

  defp degraded?(status) when is_binary(status) do
    status in ["degraded", "marginal", "off_nominal", "partial"]
  end

  defp degraded?(_status), do: false

  def planned_attitude_target_id(row) do
    TimelineDiffFields.first_string(row, [
      "planned_attitude_target_id",
      "source_attitude_target_id",
      ["source_activity_context", "attitude_target_id"],
      ["source_activity_context", "attitude_target", "id"],
      ["source_activity_context", "attitude_target", "target_id"]
    ])
  end

  def realized_attitude_target_id(row) do
    TimelineDiffFields.first_string(row, [
      "realized_attitude_target_id",
      "replacement_attitude_target_id",
      ["replacement_activity_context", "attitude_target_id"],
      ["replacement_activity_context", "attitude_target", "id"],
      ["replacement_activity_context", "attitude_target", "target_id"]
    ])
  end

  def planned_attitude_mode(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "planned_attitude_mode",
        "source_attitude_mode",
        ["source_activity_context", "attitude_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def realized_attitude_mode(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "realized_attitude_mode",
        "replacement_attitude_mode",
        ["replacement_activity_context", "attitude_mode"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def attitude_status(row) do
    status =
      TimelineDiffFields.first_string(row, [
        "realized_attitude_status",
        "replacement_realized_attitude_status",
        ["replacement_activity_context", "realized_attitude_status"],
        ["replacement_activity_context", "attitude_status"],
        "attitude_status",
        "replacement_attitude_status",
        "source_realized_attitude_status",
        ["source_activity_context", "realized_attitude_status"],
        ["source_activity_context", "attitude_status"]
      ])

    ScalarValues.normalized_status_token(status)
  end

  def attitude_error_deg(row) do
    TimelineDiffFields.first_number(row, [
      "realized_attitude_error_deg",
      "replacement_realized_attitude_error_deg",
      ["replacement_activity_context", "realized_attitude_error_deg"],
      ["replacement_activity_context", "attitude_error_deg"],
      "attitude_error_deg",
      "replacement_attitude_error_deg",
      "source_realized_attitude_error_deg",
      ["source_activity_context", "realized_attitude_error_deg"],
      ["source_activity_context", "attitude_error_deg"]
    ])
  end

  def attitude_model(row) do
    TimelineDiffFields.first_string(row, [
      "attitude_model",
      "realized_attitude_model",
      "replacement_attitude_model",
      ["replacement_activity_context", "attitude_model"],
      "source_attitude_model",
      ["source_activity_context", "attitude_model"]
    ])
  end

  def attitude_source(row) do
    TimelineDiffFields.first_string(row, [
      "attitude_source",
      "realized_attitude_source",
      "replacement_attitude_source",
      ["replacement_activity_context", "attitude_source"],
      "source_attitude_source",
      ["source_activity_context", "attitude_source"]
    ])
  end

  def target_priority(row) do
    TimelineDiffFields.first_number(row, [
      "target_priority",
      "priority",
      "replacement_target_priority",
      "replacement_priority",
      ["replacement_activity_context", "target_priority"],
      ["replacement_activity_context", "priority"],
      ["replacement_activity_context", "target", "target_priority"],
      ["replacement_activity_context", "target", "priority"],
      ["replacement_target", "target_priority"],
      ["replacement_target", "priority"],
      "source_target_priority",
      "source_priority",
      ["source_activity_context", "target_priority"],
      ["source_activity_context", "priority"],
      ["source_activity_context", "target", "target_priority"],
      ["source_activity_context", "target", "priority"],
      ["source_target", "target_priority"],
      ["source_target", "priority"]
    ])
  end

  def target_number(row, field) do
    target_field = "target_#{field}"
    replacement_field = "replacement_#{target_field}"
    source_field = "source_#{target_field}"

    TimelineDiffFields.first_number(row, [
      target_field,
      field,
      replacement_field,
      "replacement_#{field}",
      ["replacement_activity_context", target_field],
      ["replacement_activity_context", field],
      ["replacement_activity_context", "target", target_field],
      ["replacement_activity_context", "target", field],
      ["replacement_target", target_field],
      ["replacement_target", field],
      source_field,
      "source_#{field}",
      ["source_activity_context", target_field],
      ["source_activity_context", field],
      ["source_activity_context", "target", target_field],
      ["source_activity_context", "target", field],
      ["source_target", target_field],
      ["source_target", field]
    ])
  end

  def target_priority_source(row) do
    [
      row["target_priority_source"],
      row["replacement_target_priority_source"],
      get_in(row, ["replacement_activity_context", "target_priority_source"]),
      get_in(row, ["replacement_activity_context", "target", "target_priority_source"]),
      get_in(row, ["replacement_target", "target_priority_source"]),
      row["source_target_priority_source"],
      get_in(row, ["source_activity_context", "target_priority_source"]),
      get_in(row, ["source_activity_context", "target", "target_priority_source"]),
      get_in(row, ["source_target", "target_priority_source"])
    ]
    |> Enum.map(fn value -> Encoding.encode_value(value) end)
    |> Enum.find(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  def target_priority_objective_ids(row) do
    [
      row["target_priority_objective_ids"],
      row["target_priority_objective_id"],
      row["replacement_target_priority_objective_ids"],
      row["replacement_target_priority_objective_id"],
      get_in(row, ["replacement_activity_context", "target_priority_objective_ids"]),
      get_in(row, ["replacement_activity_context", "target_priority_objective_id"]),
      get_in(row, ["replacement_activity_context", "target", "target_priority_objective_ids"]),
      get_in(row, ["replacement_activity_context", "target", "target_priority_objective_id"]),
      get_in(row, ["replacement_target", "target_priority_objective_ids"]),
      get_in(row, ["replacement_target", "target_priority_objective_id"]),
      row["source_target_priority_objective_ids"],
      row["source_target_priority_objective_id"],
      get_in(row, ["source_activity_context", "target_priority_objective_ids"]),
      get_in(row, ["source_activity_context", "target_priority_objective_id"]),
      get_in(row, ["source_activity_context", "target", "target_priority_objective_ids"]),
      get_in(row, ["source_activity_context", "target", "target_priority_objective_id"]),
      get_in(row, ["source_target", "target_priority_objective_ids"]),
      get_in(row, ["source_target", "target_priority_objective_id"])
    ]
    |> List.flatten()
    |> Enum.map(fn value -> Encoding.encode_value(value) end)
    |> Enum.filter(fn value -> ScalarValues.stable_id_string?(value) end)
    |> Enum.uniq()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  def target_priority_objective_type(row) do
    [
      row["target_priority_objective_type"],
      row["replacement_target_priority_objective_type"],
      get_in(row, ["replacement_activity_context", "target_priority_objective_type"]),
      get_in(row, ["replacement_activity_context", "target", "target_priority_objective_type"]),
      get_in(row, ["replacement_target", "target_priority_objective_type"]),
      row["source_target_priority_objective_type"],
      get_in(row, ["source_activity_context", "target_priority_objective_type"]),
      get_in(row, ["source_activity_context", "target", "target_priority_objective_type"]),
      get_in(row, ["source_target", "target_priority_objective_type"])
    ]
    |> Enum.map(fn value -> Encoding.encode_value(value) end)
    |> Enum.find(fn value -> ScalarValues.stable_id_string?(value) end)
  end

  def image_quality_status(row) do
    TimelineDiffFields.first_string(row, [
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
    TimelineDiffFields.first_string(row, [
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

  def image_quality_score(row) do
    value =
      TimelineDiffFields.first_number(row, [
        "image_quality_score",
        "replacement_image_quality_score",
        "replacement_product_quality_score",
        "replacement_quality_score",
        ["replacement_activity_context", "image_quality_score"],
        ["replacement_activity_context", "product_quality_score"],
        ["replacement_activity_context", "quality_score"],
        ["replacement_activity_context", "quality", "image_quality_score"],
        ["replacement_activity_context", "quality", "product_quality_score"],
        ["replacement_activity_context", "quality", "score"],
        "source_image_quality_score",
        "source_product_quality_score",
        "source_quality_score",
        ["source_activity_context", "image_quality_score"],
        ["source_activity_context", "product_quality_score"],
        ["source_activity_context", "quality_score"],
        ["source_activity_context", "quality", "image_quality_score"],
        ["source_activity_context", "quality", "product_quality_score"],
        ["source_activity_context", "quality", "score"]
      ])

    FeedbackNumericValues.unit_interval_number_or_nil(value)
  end

  def cloud_cover_fraction(row) do
    value =
      TimelineDiffFields.first_number(row, [
        "cloud_cover_fraction",
        "replacement_cloud_cover_fraction",
        "replacement_cloud_fraction",
        "replacement_cloud_cover",
        ["replacement_activity_context", "cloud_cover_fraction"],
        ["replacement_activity_context", "cloud_fraction"],
        ["replacement_activity_context", "cloud_cover"],
        ["replacement_activity_context", "quality", "cloud_cover_fraction"],
        ["replacement_activity_context", "quality", "cloud_fraction"],
        ["replacement_activity_context", "quality", "cloud_cover"],
        "source_cloud_cover_fraction",
        "source_cloud_fraction",
        "source_cloud_cover",
        ["source_activity_context", "cloud_cover_fraction"],
        ["source_activity_context", "cloud_fraction"],
        ["source_activity_context", "cloud_cover"],
        ["source_activity_context", "quality", "cloud_cover_fraction"],
        ["source_activity_context", "quality", "cloud_fraction"],
        ["source_activity_context", "quality", "cloud_cover"]
      ])

    FeedbackNumericValues.unit_interval_number_or_nil(value)
  end

  def blur_score(row) do
    value =
      TimelineDiffFields.first_number(row, [
        "blur_score",
        "replacement_blur_score",
        "replacement_image_blur_score",
        "replacement_sharpness_loss_fraction",
        ["replacement_activity_context", "blur_score"],
        ["replacement_activity_context", "image_blur_score"],
        ["replacement_activity_context", "sharpness_loss_fraction"],
        ["replacement_activity_context", "quality", "blur_score"],
        ["replacement_activity_context", "quality", "image_blur_score"],
        ["replacement_activity_context", "quality", "sharpness_loss_fraction"],
        "source_blur_score",
        "source_image_blur_score",
        "source_sharpness_loss_fraction",
        ["source_activity_context", "blur_score"],
        ["source_activity_context", "image_blur_score"],
        ["source_activity_context", "sharpness_loss_fraction"],
        ["source_activity_context", "quality", "blur_score"],
        ["source_activity_context", "quality", "image_blur_score"],
        ["source_activity_context", "quality", "sharpness_loss_fraction"]
      ])

    FeedbackNumericValues.unit_interval_number_or_nil(value)
  end
end
