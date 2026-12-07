defmodule Orbital.ReplanningEvidence.TimelineDiffObservation.Identity do
  @moduledoc """
  Observation target and product identity fields, payloads and pressure events for timeline-diff rows.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers
  alias Orbital.ReplanningEvidence.TimelineDiffFields

  alias Orbital.ReplanningEvidence.TimelineDiffObservation.Events,
    as: TimelineDiffObservationEvents

  defp observation_product_identity_reasons(row) do
    [
      "timeline_diff_changed_activity",
      "timeline_diff_changed_observation_product_identity"
    ] ++
      Enum.map(
        observation_product_identity_mismatch_fields(row),
        &"#{&1}_mismatch"
      )
  end

  defp observation_product_identity_mismatch_fields(row) do
    ["collection", "product", "product_ids", "payload", "instrument"]
    |> Enum.filter(&(explicit_observation_product_identity_match_status(row, &1) == "mismatch"))
  end

  defp observation_product_identity_match_status(row, "product_ids") do
    explicit_observation_product_identity_match_status(row, "product_ids") ||
      TimelineDiffFields.match_status(
        observation_identity_ids(row, "planned", "product"),
        observation_identity_ids(row, "realized", "product")
      )
  end

  defp observation_product_identity_match_status(row, field) do
    explicit_observation_product_identity_match_status(row, field) ||
      TimelineDiffFields.match_status(
        observation_identity_id(row, "planned", field),
        observation_identity_id(row, "realized", field)
      )
  end

  defp explicit_observation_product_identity_match_status(row, field) do
    status_field = "#{field}_match_status"

    TimelineDiffFields.first_string(row, [
      status_field,
      "replacement_#{status_field}",
      ["replacement_activity_context", status_field],
      "source_#{status_field}",
      ["source_activity_context", status_field]
    ])
    |> ScalarValues.normalized_status_token()
  end

  defp observation_identity_id(row, "planned", field) do
    id_field = "#{field}_id"

    TimelineDiffFields.first_stable_id(row, [
      "planned_#{id_field}",
      "source_planned_#{id_field}",
      "source_#{id_field}",
      ["source_activity_context", "planned_#{id_field}"],
      ["source_activity_context", id_field],
      ["source_activity_context", field, id_field],
      ["source_activity_context", field, "id"],
      ["source_#{field}", id_field],
      ["source_#{field}", "id"]
    ])
  end

  defp observation_identity_id(row, "realized", field) do
    id_field = "#{field}_id"

    TimelineDiffFields.first_stable_id(row, [
      "realized_#{id_field}",
      "replacement_realized_#{id_field}",
      "replacement_#{id_field}",
      ["replacement_activity_context", "realized_#{id_field}"],
      ["replacement_activity_context", id_field],
      ["replacement_activity_context", field, id_field],
      ["replacement_activity_context", field, "id"],
      ["replacement_#{field}", id_field],
      ["replacement_#{field}", "id"]
    ])
  end

  defp observation_identity_ids(row, side, "product") do
    fields =
      case side do
        "planned" ->
          [
            "planned_product_ids",
            "planned_data_product_ids",
            "source_planned_product_ids",
            "source_planned_data_product_ids",
            "source_product_ids",
            "source_data_product_ids",
            "source_products",
            "source_data_products",
            ["source_activity_context", "planned_product_ids"],
            ["source_activity_context", "planned_data_product_ids"],
            ["source_activity_context", "product_ids"],
            ["source_activity_context", "data_product_ids"],
            ["source_activity_context", "products"],
            ["source_activity_context", "data_products"]
          ]

        "realized" ->
          [
            "realized_product_ids",
            "realized_data_product_ids",
            "replacement_realized_product_ids",
            "replacement_realized_data_product_ids",
            "replacement_product_ids",
            "replacement_data_product_ids",
            "replacement_products",
            "replacement_data_products",
            ["replacement_activity_context", "realized_product_ids"],
            ["replacement_activity_context", "realized_data_product_ids"],
            ["replacement_activity_context", "product_ids"],
            ["replacement_activity_context", "data_product_ids"],
            ["replacement_activity_context", "products"],
            ["replacement_activity_context", "data_products"]
          ]
      end

    fields
    |> Enum.map(&TimelineDiffFields.field_value(row, &1))
    |> Kernel.++([
      observation_identity_id(row, side, "product")
    ])
    |> Enum.flat_map(&ScoreTermIdentifiers.product_id_values(&1))
    |> Enum.filter(&ScalarValues.stable_id_string?(&1))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp observation_target_match_status(row) do
    explicit_observation_target_match_status(row) ||
      TimelineDiffFields.match_status(
        planned_observation_target_id(row),
        realized_observation_target_id(row)
      )
  end

  defp explicit_observation_target_match_status(row) do
    TimelineDiffFields.first_string(row, [
      "target_match_status",
      "replacement_target_match_status",
      ["replacement_activity_context", "target_match_status"],
      "source_target_match_status",
      ["source_activity_context", "target_match_status"]
    ])
    |> ScalarValues.normalized_status_token()
  end

  defp planned_observation_target_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "planned_target_id",
      "source_planned_target_id",
      "source_target_id",
      ["source_activity_context", "planned_target_id"],
      ["source_activity_context", "target_id"],
      ["source_activity_context", "target", "target_id"],
      ["source_activity_context", "target", "id"],
      ["source_target", "target_id"],
      ["source_target", "id"]
    ])
  end

  defp realized_observation_target_id(row) do
    TimelineDiffFields.first_stable_id(row, [
      "realized_target_id",
      "replacement_realized_target_id",
      "replacement_target_id",
      ["replacement_activity_context", "realized_target_id"],
      ["replacement_activity_context", "target_id"],
      ["replacement_activity_context", "target", "target_id"],
      ["replacement_activity_context", "target", "id"],
      ["replacement_target", "target_id"],
      ["replacement_target", "id"]
    ])
  end

  def timeline_diff_changed_observation_target_identity_gap?(row) do
    ScalarValues.stable_id_string?(planned_observation_target_id(row)) and
      explicit_observation_target_match_status(row) ==
        "mismatch"
  end

  def timeline_diff_changed_observation_target_identity_event(row, source_path) do
    planned_target_id =
      planned_observation_target_id(row)

    %{
      "type" => "observation_success_feedback",
      "target_id" => planned_target_id,
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffFields.window_end_s(row),
      "observation_success_factor" => 0.0,
      "target_match_status" => observation_target_match_status(row),
      "planned_target_id" => planned_target_id,
      "realized_target_id" => realized_observation_target_id(row),
      "observation_result" =>
        TimelineDiffObservationEvents.timeline_diff_changed_observation_result(row),
      "realized_status" => TimelineDiffFields.realized_status(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => [
        "timeline_diff_changed_activity",
        "timeline_diff_changed_observation_target_identity",
        "target_mismatch"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => planned_target_id,
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end

  def timeline_diff_changed_observation_product_identity_gap?(row) do
    ScalarValues.stable_id_string?(planned_observation_target_id(row)) and
      observation_product_identity_mismatch_fields(row) !=
        []
  end

  def timeline_diff_changed_observation_product_identity_event(row, source_path) do
    planned_target_id =
      planned_observation_target_id(row)

    %{
      "type" => "observation_success_feedback",
      "target_id" => planned_target_id,
      "scenario_id" => TimelineDiffFields.scenario_id(row),
      "source_starts_at_s" => TimelineDiffFields.window_start_s(row),
      "source_ends_at_s" => TimelineDiffFields.window_end_s(row),
      "observation_success_factor" => 0.0,
      "observation_result" =>
        TimelineDiffObservationEvents.timeline_diff_changed_observation_result(row),
      "realized_status" => TimelineDiffFields.realized_status(row),
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => TimelineDiffFields.changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => TimelineDiffFields.status_transition(row),
      "transition_type" => TimelineDiffFields.transition_field(row, "transition_type"),
      "transition_category" => TimelineDiffFields.transition_field(row, "transition_category"),
      "transition_reason" => TimelineDiffFields.transition_reason(row),
      "requires_operator_review" =>
        TimelineDiffFields.transition_field(
          row,
          "requires_operator_review"
        ),
      "derivation_reasons" => observation_product_identity_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => planned_target_id,
      "trust_boundary" => TimelineDiffFields.trust_boundary(row)
    }
    |> Map.merge(payload(row))
    |> Encoding.compact_map()
  end

  defp payload(row) do
    row
    |> identity_group("collection")
    |> Map.merge(
      identity_group(
        row,
        "product"
      )
    )
    |> Map.merge(product_ids_group(row))
    |> Map.merge(
      identity_group(
        row,
        "payload"
      )
    )
    |> Map.merge(
      identity_group(
        row,
        "instrument"
      )
    )
    |> Map.put(
      "observation_identity_mismatch_fields",
      observation_product_identity_mismatch_fields(row)
    )
  end

  defp identity_group(row, field) do
    id_field = "#{field}_id"

    %{
      id_field =>
        observation_identity_id(
          row,
          "realized",
          field
        ),
      "planned_#{id_field}" =>
        observation_identity_id(
          row,
          "planned",
          field
        ),
      "realized_#{id_field}" =>
        observation_identity_id(
          row,
          "realized",
          field
        ),
      "#{field}_match_status" =>
        observation_product_identity_match_status(
          row,
          field
        )
    }
  end

  defp product_ids_group(row) do
    %{
      "product_ids" =>
        observation_identity_ids(
          row,
          "realized",
          "product"
        ),
      "planned_product_ids" =>
        observation_identity_ids(
          row,
          "planned",
          "product"
        ),
      "realized_product_ids" =>
        observation_identity_ids(
          row,
          "realized",
          "product"
        ),
      "product_ids_match_status" =>
        observation_product_identity_match_status(
          row,
          "product_ids"
        )
    }
  end
end
