defmodule Orbital.ReplanningEvidence.ObjectiveTradeoffPressureBranches do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    ReplanningEvidence.ObjectiveActivityIdentifiers,
    ReplanningEvidence.ObjectivePressureRows,
    ReplanningEvidence.ObjectiveTargetIdentifiers,
    ReplanningEvidence.ObjectiveTradeoffMetrics,
    ReplanningEvidence.ObjectiveTradeoffTargets,
    CampaignEvidence.ScalarValues,
    CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers
  }

  def branch(row, source_path, index) do
    row = normalize_row(row)

    row
    |> pressure_events(source_path)
    |> case do
      [] ->
        []

      events ->
        identity = row["branch_id"] || row["scenario_id"] || row["id"] || index

        [
          %{
            "id" => "derived_objective_tradeoff_pressure_#{Branch.fragment(identity)}",
            "label" => "Derived objective tradeoff pressure #{identity}",
            "events" => events,
            "metadata" =>
              %{
                "derived_source" => source_path,
                "objective_tradeoff_rank" => row["rank"],
                "objective_tradeoff_selected" => row["selected"],
                "score_delta_from_selected" => row["score_delta_from_selected"]
              }
              |> Encoding.compact_map()
          }
        ]
    end
  end

  def pressure_events(row, source_path) do
    []
    |> Kernel.++(downlink_gap_events(row, source_path))
    |> Kernel.++(target_gap_events(row, source_path))
  end

  def normalize_row(row) do
    row
    |> normalize_selected()
    |> ObjectivePressureRows.normalize()
  end

  defp normalize_selected(%{"selected" => selected} = row) do
    case ScalarValues.json_boolean_value(selected) do
      value when is_boolean(value) -> Map.put(row, "selected", value)
      _value -> row
    end
  end

  defp normalize_selected(row), do: row

  defp downlink_gap_events(row, source_path) do
    required_downlink_mb = ObjectiveTradeoffMetrics.required_downlink_mb(row)
    planned_downlink_mb = ObjectiveTradeoffMetrics.planned_downlink_mb(row)
    required_contacts = ObjectiveTradeoffMetrics.required_contacts(row)
    planned_contacts = ObjectiveTradeoffMetrics.planned_contacts(row)
    latency_gap? = ObjectiveTradeoffMetrics.collection_latency_gap?(row)

    volume_gap? =
      is_number(required_downlink_mb) and required_downlink_mb > planned_downlink_mb

    contact_gap? =
      ObjectiveTradeoffMetrics.downlink_objective?(row) and is_number(required_contacts) and
        required_contacts > planned_contacts

    if volume_gap? or contact_gap? or latency_gap? do
      [
        %{
          "type" => "downlink_completion_gap",
          "objective_id" => row["id"] || row["objective_id"],
          "objective_type" => row["objective"] || row["objective_type"],
          "latency_objective" =>
            if(ObjectiveTradeoffMetrics.collection_latency_objective?(row), do: true),
          "target_id" => ScoreTermIdentifiers.primary_target_id(row),
          "scenario_id" => ScoreTermIdentifiers.scenario_id(row),
          "branch_id" => row["branch_id"],
          "ground_station_id" => ScoreTermIdentifiers.station_id(row),
          "collection_id" => ScoreTermIdentifiers.collection_id(row),
          "product_id" => ScoreTermIdentifiers.product_id(row),
          "product_ids" => ScoreTermIdentifiers.product_ids(row),
          "payload_id" => ScoreTermIdentifiers.payload_id(row),
          "instrument_id" => ScoreTermIdentifiers.instrument_id(row),
          "required_contacts" => required_contacts || 1,
          "planned_contacts" => planned_contacts,
          "required_downlink_mb" => required_downlink_mb,
          "planned_downlink_mb" => planned_downlink_mb,
          "starts_at_s" => ObjectiveTradeoffMetrics.latency_window_start_s(row),
          "ends_at_s" => ObjectiveTradeoffMetrics.latency_window_end_s(row),
          "max_latency_s" => ObjectiveTradeoffMetrics.max_latency_s(row),
          "planned_latency_s" => ObjectiveTradeoffMetrics.planned_latency_s(row),
          "source_activity_id" => ObjectiveActivityIdentifiers.tradeoff_source_activity_id(row),
          "source_activity_ids" => ObjectiveActivityIdentifiers.tradeoff_source_activity_ids(row),
          "score" => ScalarValues.numeric_or_nil(row["score"]),
          "score_delta_from_selected" =>
            ScalarValues.numeric_or_nil(row["score_delta_from_selected"]),
          "score_terms" => row["score_terms"],
          "derivation_reasons" =>
            ObjectiveTradeoffMetrics.downlink_reasons(
              row,
              contact_gap?,
              volume_gap?,
              latency_gap?
            ),
          "feedback_source" => source_path,
          "feedback_scope" => "objective_tradeoff",
          "trust_boundary" => ObjectiveTradeoffMetrics.trust_boundary(row)
        }
        |> Encoding.compact_map()
      ]
    else
      []
    end
  end

  defp target_gap_events(row, source_path) do
    target_ids = ObjectiveTradeoffTargets.gap_target_ids(row)
    required_observations = ObjectiveTradeoffTargets.required_observations(row)
    planned_observations = ObjectiveTradeoffTargets.planned_observations(row)

    target_gap? =
      target_ids != [] and
        (ObjectiveTradeoffTargets.has_missed_targets?(row) or
           (is_number(required_observations) and required_observations > planned_observations))

    if target_gap? do
      Enum.map(target_ids, fn target_id ->
        target_spec = ObjectiveTargetIdentifiers.target_spec(row, target_id)

        %{
          "type" => "urgent_target",
          "objective_id" => row["id"] || row["objective_id"],
          "objective_type" =>
            row["objective"] || row["objective_type"] || "objective_tradeoff_target_gap",
          "target_id" => target_id,
          "scenario_id" => ScoreTermIdentifiers.scenario_id(row),
          "branch_id" => row["branch_id"],
          "priority" => ObjectiveTradeoffTargets.target_priority(row, target_spec),
          "latitude_deg" =>
            ObjectiveTradeoffTargets.target_number(row, target_spec, "latitude_deg"),
          "longitude_deg" =>
            ObjectiveTradeoffTargets.target_number(row, target_spec, "longitude_deg"),
          "minimum_elevation_deg" =>
            ObjectiveTradeoffTargets.target_number(row, target_spec, "minimum_elevation_deg"),
          "required_observations" => required_observations || 1,
          "planned_observations" => planned_observations,
          "source_activity_ids" => ObjectiveActivityIdentifiers.tradeoff_source_activity_ids(row),
          "score" => ScalarValues.numeric_or_nil(row["score"]),
          "score_delta_from_selected" =>
            ScalarValues.numeric_or_nil(row["score_delta_from_selected"]),
          "score_terms" => row["score_terms"],
          "derivation_reason" => "objective_tradeoff_target_gap",
          "derivation_reasons" => ObjectiveTradeoffTargets.target_reasons(row),
          "feedback_source" => source_path,
          "feedback_scope" => "objective_tradeoff",
          "trust_boundary" => ObjectiveTradeoffMetrics.trust_boundary(row)
        }
        |> Encoding.compact_map()
      end)
    else
      []
    end
  end
end
