defmodule Orbital.ReplanningEvidence.ObjectiveSatisfactionPressureBranches do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    ReplanningEvidence.ObjectiveActivityIdentifiers,
    ReplanningEvidence.ObjectivePressureRows,
    ReplanningEvidence.ObjectiveSatisfactionMetrics,
    ReplanningEvidence.ObjectiveSatisfactionTargets,
    ReplanningEvidence.ObjectiveTargetIdentifiers,
    ReplanningEvidence.ObservationFeedbackEvents,
    ReplanningEvidence.ObservationQualityValues,
    CampaignEvidence.ProviderResultValues,
    CampaignEvidence.ScalarValues,
    CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers
  }

  alias Orbital.CampaignEvidence.Common.CollectionLatencyObjectiveType
  alias Orbital.CampaignEvidence.Common.TargetObservationObjectiveType
  require CollectionLatencyObjectiveType
  require TargetObservationObjectiveType

  def branch(row, source_path, index) do
    row = normalize_row(row)

    row
    |> pressure_events(source_path)
    |> Enum.map(fn event ->
      objective_id = branch_identity(row, event, index)

      %{
        "id" => "derived_objective_satisfaction_#{Branch.fragment(objective_id)}",
        "label" => "Derived objective satisfaction pressure #{objective_id}",
        "events" => [event],
        "metadata" =>
          %{
            "derived_source" => source_path,
            "objective" => row["objective"],
            "objective_status" => row["status"],
            "source_objective_status" => row["_source_objective_status"]
          }
          |> Encoding.compact_map()
      }
    end)
  end

  def pressure_events(row, source_path)

  def pressure_events(%{"objective" => objective} = row, source_path)
      when objective in ["downlink_completion", "required_downlink_completion"] do
    required_contacts = ObjectiveSatisfactionMetrics.required_contacts(row)
    planned_contacts = ObjectiveSatisfactionMetrics.planned_contacts(row)
    required_downlink_mb = ObjectiveSatisfactionMetrics.required_downlink_mb(row)
    planned_downlink_mb = ObjectiveSatisfactionMetrics.planned_downlink_mb(row)

    contact_gap? =
      is_number(required_contacts) and required_contacts > planned_contacts

    volume_gap? =
      is_number(required_downlink_mb) and required_downlink_mb > planned_downlink_mb

    if ObjectivePressureRows.gap_status?(row["status"]) and (contact_gap? or volume_gap?) do
      [
        %{
          "type" => "downlink_completion_gap",
          "objective_id" => row["id"],
          "objective_type" => row["objective"],
          "scenario_id" => ScoreTermIdentifiers.scenario_id(row),
          "ground_station_id" => ScoreTermIdentifiers.station_id(row),
          "collection_id" => ScoreTermIdentifiers.collection_id(row),
          "collection_ids" => ScoreTermIdentifiers.collection_ids(row),
          "product_id" => ScoreTermIdentifiers.product_id(row),
          "product_ids" => ScoreTermIdentifiers.product_ids(row),
          "payload_id" => ScoreTermIdentifiers.payload_id(row),
          "payload_ids" => ScoreTermIdentifiers.payload_ids(row),
          "instrument_id" => ScoreTermIdentifiers.instrument_id(row),
          "instrument_ids" => ScoreTermIdentifiers.instrument_ids(row),
          "starts_at_s" => ObjectiveSatisfactionMetrics.window_start_s(row),
          "ends_at_s" => ObjectiveSatisfactionMetrics.window_end_s(row),
          "required_contacts" => required_contacts,
          "planned_contacts" => planned_contacts,
          "required_downlink_mb" => required_downlink_mb,
          "planned_downlink_mb" => planned_downlink_mb,
          "source_activity_ids" => ObjectiveSatisfactionMetrics.source_contact_ids(row),
          "derivation_reasons" =>
            ObjectiveSatisfactionMetrics.pressure_reasons(row, contact_gap?, volume_gap?),
          "feedback_source" => source_path,
          "feedback_scope" => "objective_satisfaction",
          "objective_status" => row["status"],
          "source_objective_status" => row["_source_objective_status"],
          "trust_boundary" => ObjectiveSatisfactionMetrics.trust_boundary(row)
        }
        |> Encoding.compact_map()
      ]
    else
      []
    end
  end

  def pressure_events(%{"objective" => objective} = row, source_path)
      when TargetObservationObjectiveType.is_supported(objective) or
             objective in [
               "target_coverage",
               "coverage",
               "priority_commitment",
               "target_revisit"
             ] do
    if ObjectivePressureRows.gap_status?(row["status"]) do
      row
      |> ObjectiveSatisfactionTargets.gap_target_ids()
      |> Enum.map(&target_event(row, source_path, &1))
    else
      []
    end
  end

  def pressure_events(%{"objective" => objective} = row, source_path)
      when CollectionLatencyObjectiveType.is_supported(objective) do
    if ObjectivePressureRows.gap_status?(row["status"]) do
      [
        row
        |> collection_latency_event(source_path)
        |> Encoding.compact_map()
      ]
    else
      []
    end
  end

  def pressure_events(%{"objective" => objective} = row, source_path)
      when objective in ["observation_success", "observation_quality", "image_quality"] do
    if ObjectivePressureRows.gap_status?(row["status"]) do
      row
      |> observation_quality_event(source_path)
      |> case do
        nil -> []
        event -> [event]
      end
    else
      []
    end
  end

  def pressure_events(_row, _source_path), do: []

  def normalize_row(row) do
    row
    |> ObjectivePressureRows.normalize_satisfaction_status()
    |> ObjectivePressureRows.normalize()
  end

  defp branch_identity(row, event, index) do
    base = Map.get(row, "id") || Map.get(row, "objective") || index

    case {row["objective"], event["target_id"], event["source_activity_id"]} do
      {objective, target_id, _source_activity_id}
      when objective in ["target_coverage", "coverage"] and target_id not in [nil, ""] ->
        "#{base}:#{target_id}"

      {"collection_latency", _target_id, source_activity_id}
      when source_activity_id not in [nil, ""] ->
        "#{base}:#{source_activity_id}"

      {objective, target_id, _source_activity_id}
      when objective in ["observation_success", "observation_quality", "image_quality"] and
             target_id not in [nil, ""] ->
        "#{base}:#{target_id}"

      {_objective, _target_id, _source_activity_id} ->
        base
    end
  end

  defp observation_quality_event(row, source_path) do
    target_id = ScoreTermIdentifiers.primary_target_id(row)
    explicit_factor = ObjectiveSatisfactionMetrics.observation_success_factor(row)
    image_quality_score = ObservationQualityValues.image_quality_score(row)
    image_quality_status = ObservationQualityValues.image_quality_status(row)
    image_quality_source = ObservationQualityValues.image_quality_source(row)
    cloud_cover_fraction = ObservationQualityValues.cloud_cover_fraction(row)
    blur_score = ObservationQualityValues.blur_score(row)

    quality_evidence? =
      is_number(image_quality_score) or image_quality_status not in [nil, ""] or
        is_number(cloud_cover_fraction) or is_number(blur_score)

    {quality_factor, quality_feedback_source} =
      ObservationFeedbackEvents.quality_factor(
        image_quality_score,
        image_quality_status,
        cloud_cover_fraction,
        blur_score
      )

    factor = explicit_factor || if(quality_evidence?, do: quality_factor)

    if ScalarValues.stable_id_string?(target_id) and is_number(factor) do
      %{
        "type" => "observation_success_feedback",
        "objective_id" => row["id"] || row["objective_id"],
        "objective_type" => row["objective"],
        "target_id" => target_id,
        "scenario_id" => ScoreTermIdentifiers.scenario_id(row),
        "spacecraft_id" => ScoreTermIdentifiers.spacecraft_id(row),
        "starts_at_s" => ObjectiveSatisfactionMetrics.window_start_s(row),
        "ends_at_s" => ObjectiveSatisfactionMetrics.window_end_s(row),
        "priority" => ObjectiveSatisfactionTargets.target_priority(row, %{}),
        "required_observations" => ObjectiveSatisfactionTargets.required_target_observations(row),
        "observation_success_factor" => factor,
        "image_quality_score" => image_quality_score,
        "image_quality_status" => image_quality_status,
        "image_quality_source" => image_quality_source,
        "cloud_cover_fraction" => cloud_cover_fraction,
        "blur_score" => blur_score,
        "source_activity_id" => ObjectiveActivityIdentifiers.source_activity_id(row),
        "source_activity_ids" => ObjectiveActivityIdentifiers.source_activity_ids(row),
        "derivation_reasons" =>
          ObjectiveSatisfactionMetrics.observation_quality_reasons(
            row,
            explicit_factor,
            image_quality_score,
            image_quality_status,
            cloud_cover_fraction,
            blur_score
          ),
        "feedback_source" => source_path,
        "feedback_scope" => "objective_satisfaction",
        "quality_feedback_source" =>
          ObjectiveSatisfactionMetrics.quality_feedback_source(quality_feedback_source),
        "objective_status" => row["status"],
        "source_objective_status" => row["_source_objective_status"],
        "trust_boundary" => ObjectiveSatisfactionMetrics.trust_boundary(row)
      }
      |> Encoding.compact_map()
    end
  end

  defp collection_latency_event(row, source_path) do
    required_downlink_mb = ObjectiveSatisfactionMetrics.required_downlink_mb(row)
    planned_downlink_mb = ObjectiveSatisfactionMetrics.planned_downlink_mb(row)

    %{
      "type" => "downlink_completion_gap",
      "objective_id" => row["id"] || row["objective_id"],
      "objective_type" => CollectionLatencyObjectiveType.canonical(row["objective"]),
      "latency_objective" => true,
      "target_id" => ScoreTermIdentifiers.primary_target_id(row),
      "scenario_id" => ScoreTermIdentifiers.scenario_id(row),
      "ground_station_id" => ScoreTermIdentifiers.station_id(row),
      "collection_id" => ScoreTermIdentifiers.collection_id(row),
      "collection_ids" => ScoreTermIdentifiers.collection_ids(row),
      "product_id" => ScoreTermIdentifiers.product_id(row),
      "product_ids" => ScoreTermIdentifiers.product_ids(row),
      "payload_id" => ScoreTermIdentifiers.payload_id(row),
      "payload_ids" => ScoreTermIdentifiers.payload_ids(row),
      "instrument_id" => ScoreTermIdentifiers.instrument_id(row),
      "instrument_ids" => ScoreTermIdentifiers.instrument_ids(row),
      "starts_at_s" => ObjectiveSatisfactionMetrics.latency_window_start_s(row),
      "ends_at_s" => ObjectiveSatisfactionMetrics.latency_window_end_s(row),
      "required_contacts" =>
        ObjectiveSatisfactionMetrics.required_collection_latency_contacts(row),
      "planned_contacts" => ObjectiveSatisfactionMetrics.planned_contacts(row),
      "required_downlink_mb" => required_downlink_mb,
      "planned_downlink_mb" => planned_downlink_mb,
      "max_latency_s" => ObjectiveSatisfactionMetrics.max_latency_s(row),
      "planned_latency_s" => ObjectiveSatisfactionMetrics.planned_latency_s(row),
      "source_activity_id" => ObjectiveActivityIdentifiers.source_activity_id(row),
      "source_activity_ids" => ObjectiveActivityIdentifiers.source_activity_ids(row),
      "missed_downlink_activity_id" =>
        ObjectiveActivityIdentifiers.missed_downlink_activity_id(row),
      "missed_downlink_activity_ids" =>
        ObjectiveActivityIdentifiers.missed_downlink_activity_ids(row),
      "realized_status" => row["realized_status"],
      "contact_result" => ProviderResultValues.artifact_value(row["contact_result"]),
      "derivation_reasons" => ObjectiveSatisfactionMetrics.collection_latency_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "objective_satisfaction",
      "objective_status" => row["status"],
      "source_objective_status" => row["_source_objective_status"],
      "trust_boundary" => ObjectiveSatisfactionMetrics.trust_boundary(row)
    }
  end

  defp target_event(row, source_path, target_id) do
    target_spec = ObjectiveTargetIdentifiers.target_spec(row, target_id)

    %{
      "type" => "urgent_target",
      "objective_id" => row["id"],
      "objective_type" => ObjectiveSatisfactionTargets.target_objective_type(row["objective"]),
      "target_id" => target_id,
      "scenario_id" => ScoreTermIdentifiers.scenario_id(row),
      "spacecraft_id" => ScoreTermIdentifiers.spacecraft_id(row),
      "starts_at_s" => ObjectiveSatisfactionMetrics.window_start_s(row),
      "ends_at_s" => ObjectiveSatisfactionMetrics.window_end_s(row),
      "priority" => ObjectiveSatisfactionTargets.target_priority(row, target_spec),
      "latitude_deg" =>
        ObjectiveSatisfactionTargets.target_number(row, target_spec, "latitude_deg"),
      "longitude_deg" =>
        ObjectiveSatisfactionTargets.target_number(row, target_spec, "longitude_deg"),
      "minimum_elevation_deg" =>
        ObjectiveSatisfactionTargets.target_number(row, target_spec, "minimum_elevation_deg"),
      "candidate_windows" => ObjectiveSatisfactionTargets.candidate_windows(row),
      "allowed_scenario_ids" => ObjectiveSatisfactionTargets.allowed_scenario_ids(row),
      "spacecraft_constraints" => ObjectiveSatisfactionTargets.allowed_scenario_ids(row),
      "coverage_objective_id" => ObjectiveSatisfactionTargets.coverage_objective_id(row),
      "planned_observations" =>
        ObjectiveSatisfactionTargets.planned_target_observations(row, target_id),
      "required_observations" => ObjectiveSatisfactionTargets.required_target_observations(row),
      "source_activity_ids" => ObjectiveActivityIdentifiers.source_observation_ids(row),
      "derivation_reason" => "objective_satisfaction_#{row["status"]}",
      "derivation_reasons" => ObjectiveSatisfactionTargets.target_reasons(row),
      "feedback_source" => source_path,
      "feedback_scope" => "objective_satisfaction",
      "objective_status" => row["status"],
      "source_objective_status" => row["_source_objective_status"],
      "trust_boundary" => ObjectiveSatisfactionMetrics.trust_boundary(row)
    }
    |> Encoding.compact_map()
  end
end
