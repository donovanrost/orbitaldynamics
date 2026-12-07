defmodule Orbital.ReplanningEvidence.ScoreTermPressureBranches do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.ObjectivePressure.Contexts, as: ObjectivePressureContexts
  alias Orbital.ReplanningEvidence.ObjectivePressureRows
  alias Orbital.ReplanningEvidence.ObjectiveTargetIdentifiers
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers
  alias Orbital.ReplanningEvidence.ScoreTermPressureMetrics
  alias Orbital.ReplanningEvidence.ScoreTermValues

  @target_id_fields [
    "target_id",
    "target",
    "target_ids",
    "targets",
    "target_specs",
    "required_target",
    "required_targets",
    "committed_target",
    "committed_targets",
    "priority_target",
    "priority_targets",
    "candidate_target",
    "candidate_targets",
    "uncovered_target",
    "uncovered_targets",
    "unsatisfied_target",
    "unsatisfied_targets",
    "missing_target",
    "missing_targets",
    "missed_target",
    "missed_targets",
    "missed_observation_target",
    "missed_observation_targets",
    "revisit_target",
    "revisit_targets",
    "required_revisit_target",
    "required_revisit_targets",
    "missing_revisit_target",
    "missing_revisit_targets",
    "coverage_target",
    "coverage_targets",
    "required_coverage_target",
    "required_coverage_targets",
    "missing_coverage_target",
    "missing_coverage_targets",
    "target_gap_target",
    "target_gap_targets",
    "missed_target_ids",
    "missed_observation_target_ids",
    "required_target_ids",
    "candidate_target_ids",
    "uncovered_target_ids",
    "unsatisfied_target_ids",
    "missing_target_ids",
    "revisit_target_ids",
    "required_revisit_target_ids",
    "missing_revisit_target_ids",
    "coverage_target_ids",
    "required_coverage_target_ids",
    "missing_coverage_target_ids",
    "target_gap_ids"
  ]

  def branch(row, source_path, index) do
    row = normalize_row(row)
    events = pressure_events(row, source_path)

    case events do
      [] ->
        []

      events ->
        identity =
          row["id"] || row["branch_id"] || row["scenario_id"] ||
            event_identity(events) || index

        [
          %{
            "id" => "derived_score_term_pressure_#{Branch.fragment(identity)}",
            "label" => "Derived score-term pressure #{identity}",
            "events" => events,
            "metadata" =>
              %{
                "derived_source" => source_path,
                "score_term_key" => row["term_key"],
                "score_term_value" => ScoreTermValues.value(row),
                "score_term_selected" => row["selected"]
              }
              |> Encoding.compact_map()
          }
        ]
    end
  end

  def pressure_events(row, source_path) do
    row = normalize_row(row)

    []
    |> Kernel.++(collection_latency_gap_events(row, source_path))
    |> Kernel.++(downlink_gap_events(row, source_path))
    |> Kernel.++(target_gap_events(row, source_path))
  end

  def normalize_row(row) do
    row
    |> normalize_field("term_key")
    |> ObjectivePressureRows.normalize()
  end

  defp normalize_field(row, field) do
    case Map.get(row, field) do
      value when value in [nil, ""] -> row
      value -> Map.put(row, field, ScoreTermValues.key(value))
    end
  end

  defp event_identity(events) do
    Enum.find_value(events, fn event ->
      event["ground_station_id"] || event["target_id"] || event["objective_id"]
    end)
  end

  defp collection_latency_gap_events(row, source_path) do
    max_latency_s = ScoreTermPressureMetrics.max_latency_s(row)
    planned_latency_s = ScoreTermPressureMetrics.planned_latency_s(row)
    latency_gap = ScoreTermPressureMetrics.latency_gap(row)

    latency_gap? =
      ScoreTermPressureMetrics.collection_latency_objective?(row) and
        (ScalarValues.positive_number?(latency_gap) or
           (is_number(max_latency_s) and
              (is_nil(planned_latency_s) or planned_latency_s > max_latency_s)))

    if latency_gap? and collection_latency_routed?(row) do
      planned_downlink_mb = ScoreTermPressureMetrics.planned_downlink_mb(row)
      downlink_gap = ScoreTermPressureMetrics.downlink_gap(row)

      [
        %{
          "type" => "downlink_completion_gap",
          "objective_id" => row["objective_id"] || row["id"],
          "objective_type" => row["objective"] || row["objective_type"] || "collection_latency",
          "latency_objective" => true,
          "target_id" => primary_target_id(row),
          "scenario_id" => scenario_id(row),
          "branch_id" => row["branch_id"],
          "ground_station_id" => ScoreTermIdentifiers.station_id(row),
          "collection_id" => ScoreTermIdentifiers.collection_id(row),
          "collection_ids" => ScoreTermIdentifiers.collection_ids(row),
          "product_id" => ScoreTermIdentifiers.product_id(row),
          "product_ids" => ScoreTermIdentifiers.product_ids(row),
          "payload_id" => ScoreTermIdentifiers.payload_id(row),
          "payload_ids" => ScoreTermIdentifiers.payload_ids(row),
          "instrument_id" => ScoreTermIdentifiers.instrument_id(row),
          "instrument_ids" => ScoreTermIdentifiers.instrument_ids(row),
          "starts_at_s" => ScoreTermPressureMetrics.latency_window_start_s(row),
          "ends_at_s" => ScoreTermPressureMetrics.latency_window_end_s(row),
          "required_contacts" =>
            ScoreTermPressureMetrics.required_contacts(
              row,
              ScoreTermPressureMetrics.contact_gap(row)
            ),
          "planned_contacts" => ScoreTermPressureMetrics.planned_contacts(row),
          "required_downlink_mb" =>
            ScoreTermPressureMetrics.required_downlink_mb(row, downlink_gap),
          "planned_downlink_mb" => planned_downlink_mb,
          "max_latency_s" => max_latency_s,
          "planned_latency_s" => planned_latency_s,
          "source_activity_id" => ScoreTermIdentifiers.source_activity_id(row),
          "source_activity_ids" => ScoreTermIdentifiers.source_activity_ids(row),
          "score_term_key" => row["term_key"],
          "score_term_value" => ScoreTermValues.value(row),
          "timeline_score" => ScalarValues.numeric_or_nil(row["timeline_score"]),
          "score_terms" => row["score_terms"],
          "downlink_demand_sources" => [ScoreTermPressureMetrics.downlink_source(row)],
          "downlink_completion_sources" => [ScoreTermPressureMetrics.downlink_source(row)],
          "derivation_reasons" => ScoreTermPressureMetrics.latency_reasons(row, latency_gap),
          "feedback_source" => source_path,
          "feedback_scope" => "score_term",
          "trust_boundary" => ScoreTermPressureMetrics.trust_boundary(row)
        }
        |> Encoding.compact_map()
      ]
    else
      []
    end
  end

  defp downlink_gap_events(row, source_path) do
    station_id = ScoreTermIdentifiers.station_id(row)
    downlink_gap = ScoreTermPressureMetrics.downlink_gap(row)
    contact_gap = ScoreTermPressureMetrics.contact_gap(row)

    cond do
      not ScalarValues.stable_id_string?(station_id) ->
        []

      not (ScalarValues.positive_number?(downlink_gap) or
               ScalarValues.positive_number?(contact_gap)) ->
        []

      true ->
        planned_downlink_mb = ScoreTermPressureMetrics.planned_downlink_mb(row)
        planned_contacts = ScoreTermPressureMetrics.planned_contacts(row)

        [
          %{
            "type" => "downlink_completion_gap",
            "objective_id" => row["objective_id"] || row["id"],
            "objective_type" => row["objective"] || row["objective_type"] || "score_term_gap",
            "scenario_id" => scenario_id(row),
            "branch_id" => row["branch_id"],
            "ground_station_id" => station_id,
            "collection_id" => ScoreTermIdentifiers.collection_id(row),
            "collection_ids" => ScoreTermIdentifiers.collection_ids(row),
            "product_id" => ScoreTermIdentifiers.product_id(row),
            "product_ids" => ScoreTermIdentifiers.product_ids(row),
            "payload_id" => ScoreTermIdentifiers.payload_id(row),
            "payload_ids" => ScoreTermIdentifiers.payload_ids(row),
            "instrument_id" => ScoreTermIdentifiers.instrument_id(row),
            "instrument_ids" => ScoreTermIdentifiers.instrument_ids(row),
            "starts_at_s" => ScoreTermPressureMetrics.window_start_s(row),
            "ends_at_s" => ScoreTermPressureMetrics.window_end_s(row),
            "required_contacts" => ScoreTermPressureMetrics.required_contacts(row, contact_gap),
            "planned_contacts" => planned_contacts,
            "required_downlink_mb" =>
              ScoreTermPressureMetrics.required_downlink_mb(row, downlink_gap),
            "planned_downlink_mb" => planned_downlink_mb,
            "source_activity_ids" => ScoreTermIdentifiers.source_activity_ids(row),
            "score_term_key" => row["term_key"],
            "score_term_value" => ScoreTermValues.value(row),
            "timeline_score" => ScalarValues.numeric_or_nil(row["timeline_score"]),
            "score_terms" => row["score_terms"],
            "downlink_demand_sources" => [ScoreTermPressureMetrics.downlink_source(row)],
            "downlink_completion_sources" => [ScoreTermPressureMetrics.downlink_source(row)],
            "derivation_reasons" =>
              ScoreTermPressureMetrics.downlink_reasons(row, contact_gap, downlink_gap),
            "feedback_source" => source_path,
            "feedback_scope" => "score_term",
            "trust_boundary" => ScoreTermPressureMetrics.trust_boundary(row)
          }
          |> Encoding.compact_map()
        ]
    end
  end

  defp target_gap_events(row, source_path) do
    target_gap = ScoreTermPressureMetrics.target_gap(row)

    if ScalarValues.positive_number?(target_gap) do
      row
      |> gap_target_ids()
      |> Enum.map(fn target_id ->
        target_spec = target_spec(row, target_id)

        %{
          "type" => "urgent_target",
          "objective_id" => row["objective_id"] || row["id"],
          "objective_type" =>
            row["objective"] || row["objective_type"] || "score_term_target_gap",
          "target_id" => target_id,
          "scenario_id" => scenario_id(row),
          "branch_id" => row["branch_id"],
          "starts_at_s" => ScoreTermPressureMetrics.window_start_s(row),
          "ends_at_s" => ScoreTermPressureMetrics.window_end_s(row),
          "priority" => ScoreTermPressureMetrics.target_priority(row, target_spec),
          "latitude_deg" =>
            ScoreTermPressureMetrics.target_number(row, target_spec, "latitude_deg"),
          "longitude_deg" =>
            ScoreTermPressureMetrics.target_number(row, target_spec, "longitude_deg"),
          "minimum_elevation_deg" =>
            ScoreTermPressureMetrics.target_number(row, target_spec, "minimum_elevation_deg"),
          "required_observations" =>
            ScoreTermPressureMetrics.required_observations(row, target_gap),
          "planned_observations" => ScoreTermPressureMetrics.planned_observations(row),
          "source_activity_ids" => ScoreTermIdentifiers.source_activity_ids(row),
          "score_term_key" => row["term_key"],
          "score_term_value" => ScoreTermValues.value(row),
          "timeline_score" => ScalarValues.numeric_or_nil(row["timeline_score"]),
          "score_terms" => row["score_terms"],
          "derivation_reason" => "score_term_target_gap",
          "derivation_reasons" => ScoreTermPressureMetrics.target_reasons(row),
          "feedback_source" => source_path,
          "feedback_scope" => "score_term",
          "trust_boundary" => ScoreTermPressureMetrics.trust_boundary(row)
        }
        |> Encoding.compact_map()
      end)
    else
      []
    end
  end

  defp collection_latency_routed?(row) do
    ScalarValues.stable_id_string?(ScoreTermIdentifiers.source_activity_id(row)) or
      ScalarValues.stable_id_string?(ScoreTermIdentifiers.station_id(row)) or
      ScalarValues.stable_id_string?(primary_target_id(row)) or
      ScalarValues.stable_id_string?(ScoreTermIdentifiers.collection_id(row)) or
      ScalarValues.stable_id_string?(ScoreTermIdentifiers.product_id(row)) or
      ScalarValues.stable_id_string?(ScoreTermIdentifiers.payload_id(row)) or
      ScalarValues.stable_id_string?(ScoreTermIdentifiers.instrument_id(row))
  end

  def primary_target_id(row) do
    row
    |> gap_target_ids()
    |> List.first()
  end

  defp scenario_id(row) do
    [
      row["scenario_id"],
      ObjectivePressureContexts.observation_context_value(row, [
        "scenario_id",
        "spacecraft_id",
        "satellite_id"
      ]),
      row["spacecraft_id"],
      row["satellite_id"]
    ]
    |> Enum.find(&ScalarValues.stable_id_string?/1)
  end

  defp gap_target_ids(row) do
    row
    |> ObjectiveTargetIdentifiers.target_id_values(@target_id_fields)
    |> Kernel.++(ObjectivePressureContexts.gap_context_target_ids(row))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp target_spec(row, target_id) do
    ObjectiveTargetIdentifiers.target_spec_from_fields(row, target_id, target_spec_fields(row))
  end

  defp target_spec_fields(row) do
    [
      row["target"],
      row["targets"],
      row["target_specs"],
      row["required_target"],
      row["required_targets"],
      row["committed_target"],
      row["committed_targets"],
      row["priority_target"],
      row["priority_targets"],
      row["candidate_target"],
      row["candidate_targets"],
      row["uncovered_target"],
      row["uncovered_targets"],
      row["unsatisfied_target"],
      row["unsatisfied_targets"],
      row["missing_target"],
      row["missing_targets"],
      row["missed_target"],
      row["missed_targets"],
      row["missed_observation_target"],
      row["missed_observation_targets"],
      row["revisit_target"],
      row["revisit_targets"],
      row["required_revisit_target"],
      row["required_revisit_targets"],
      row["missing_revisit_target"],
      row["missing_revisit_targets"],
      row["coverage_target"],
      row["coverage_targets"],
      row["required_coverage_target"],
      row["required_coverage_targets"],
      row["missing_coverage_target"],
      row["missing_coverage_targets"],
      row["target_gap_target"],
      row["target_gap_targets"]
    ]
  end
end
