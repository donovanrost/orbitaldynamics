defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffRemovedFeedbackEvents do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ProviderResultValues
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffActivityFields

  alias OrbitalDynamics.CampaignPlanner.{
    ProviderResultValues,
    ScalarValues,
    ScoreTermIdentifiers,
    TimelineDiffActivityFields
  }

  @realized_completion_statuses ~w(completed executed)

  def pressure_row?(row) do
    row["diff_status"] == "removed" and
      row["source_status"] not in @realized_completion_statuses
  end

  def events(row, source_path) do
    row
    |> activity_type()
    |> case do
      "observe" ->
        [observation_event(row, source_path)]

      type
      when type in [
             "downlink",
             "tracking",
             "command",
             "health_check",
             "maneuver",
             "impulsive_burn",
             "planned_contact",
             "contact"
           ] ->
        cond do
          downlink?(row) ->
            [downlink_event(row, source_path)]

          command?(row) ->
            [command_event(row, source_path)]

          contact?(row) ->
            [contact_event(row, source_path)]

          maneuver?(row) ->
            [maneuver_event(row, source_path)]

          true ->
            []
        end

      _type ->
        []
    end
  end

  defp activity_type(row) do
    row["source_activity_type"] ||
      get_in(row, ["source_activity_context", "activity_type"]) ||
      get_in(row, ["source_activity_context", "type"])
  end

  defp downlink?(row) do
    type = activity_type(row)
    direction = row["source_direction"] || get_in(row, ["source_activity_context", "direction"])

    type == "downlink" or (type in ["planned_contact", "contact"] and direction == "downlink")
  end

  defp contact?(row) do
    type = activity_type(row)
    direction = row["source_direction"] || get_in(row, ["source_activity_context", "direction"])

    type == "tracking" or (type in ["planned_contact", "contact"] and direction == "tracking")
  end

  defp command?(row) do
    type = activity_type(row)
    direction = row["source_direction"] || get_in(row, ["source_activity_context", "direction"])

    type in ["command", "health_check"] or
      (type in ["planned_contact", "contact"] and
         direction in ["command", "uplink", "health_check"])
  end

  defp maneuver?(row) do
    type = activity_type(row)

    operational_kind =
      row["source_operational_kind"] ||
        get_in(row, ["source_activity_context", "operational_kind"])

    type in ["maneuver", "impulsive_burn"] or operational_kind == "maneuver"
  end

  defp observation_event(row, source_path) do
    %{
      "type" => "urgent_target",
      "objective_type" => "target_revisit",
      "target_id" => target_id(row),
      "scenario_id" =>
        row["scenario_id"] || get_in(row, ["source_activity_context", "scenario_id"]),
      "required_observations" => 1,
      "planned_observations" => 0,
      "source_activity_id" => row["source_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "required_operator_action" => row["required_operator_action"],
      "derivation_reason" => "timeline_diff_removed_observation",
      "derivation_reasons" => [
        "timeline_diff_removed_activity",
        "timeline_diff_removed_observation"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  defp downlink_event(row, source_path) do
    %{
      "type" => "downlink_completion_gap",
      "scenario_id" =>
        row["scenario_id"] || get_in(row, ["source_activity_context", "scenario_id"]),
      "ground_station_id" => ground_station_id(row),
      "starts_at_s" => window_start_s(row),
      "ends_at_s" => window_end_s(row),
      "required_contacts" => required_contacts(row),
      "planned_contacts" => planned_contacts(row),
      "required_downlink_mb" => downlink_mb(row),
      "planned_downlink_mb" => 0.0,
      "source_activity_id" => row["source_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "required_operator_action" => row["required_operator_action"],
      "derivation_reasons" => [
        "timeline_diff_removed_activity",
        "timeline_diff_removed_downlink"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  defp contact_event(row, source_path) do
    %{
      "type" => "contact_success_feedback",
      "scenario_id" =>
        row["scenario_id"] || get_in(row, ["source_activity_context", "scenario_id"]),
      "ground_station_id" => ground_station_id(row),
      "starts_at_s" => window_start_s(row),
      "ends_at_s" => window_end_s(row),
      "contact_success_factor" => 0.0,
      "contact_result" => contact_result(row),
      "realized_status" => "missed",
      "source_activity_id" => row["source_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "required_operator_action" => row["required_operator_action"],
      "derivation_reasons" => [
        "timeline_diff_removed_activity",
        "timeline_diff_removed_contact"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => ground_station_id(row),
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  defp command_event(row, source_path) do
    %{
      "type" => "command_success_feedback",
      "activity_id" => row["source_activity_id"],
      "scenario_id" =>
        row["scenario_id"] || get_in(row, ["source_activity_context", "scenario_id"]),
      "starts_at_s" => window_start_s(row),
      "ends_at_s" => window_end_s(row),
      "command_success_factor" => 0.0,
      "command_result" => command_result(row),
      "realized_status" => "missed",
      "source_activity_id" => row["source_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "required_operator_action" => row["required_operator_action"],
      "derivation_reasons" => [
        "timeline_diff_removed_activity",
        "timeline_diff_removed_command"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => row["source_activity_id"],
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  defp maneuver_event(row, source_path) do
    %{
      "type" => "maneuver_success_feedback",
      "activity_id" => row["source_activity_id"],
      "scenario_id" =>
        row["scenario_id"] || get_in(row, ["source_activity_context", "scenario_id"]),
      "starts_at_s" => window_start_s(row),
      "ends_at_s" => window_end_s(row),
      "maneuver_success_factor" => 0.0,
      "maneuver_result" => maneuver_result(row),
      "realized_status" => "missed",
      "source_activity_id" => row["source_activity_id"],
      "source_activity_ids" => TimelineDiffActivityFields.source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "required_operator_action" => row["required_operator_action"],
      "derivation_reasons" => [
        "timeline_diff_removed_activity",
        "timeline_diff_removed_maneuver"
      ],
      "feedback_source" => source_path,
      "feedback_scope" => "timeline_diff",
      "feedback_key" => row["source_activity_id"],
      "trust_boundary" => TimelineDiffActivityFields.trust_boundary(row)
    }
  end

  defp contact_result(row) do
    [
      row["source_contact_result"],
      row["contact_result"],
      get_in(row, ["source_activity_context", "contact_result"])
    ]
    |> Enum.map(&ProviderResultValues.artifact_value(&1))
    |> Enum.find(&ProviderResultValues.artifact_string?(&1))
  end

  defp command_result(row) do
    [
      row["source_command_result"],
      row["command_result"],
      get_in(row, ["source_activity_context", "command_result"])
    ]
    |> Enum.map(&ProviderResultValues.artifact_value(&1))
    |> Enum.find(&ProviderResultValues.artifact_string?(&1))
  end

  defp maneuver_result(row) do
    [
      row["source_maneuver_result"],
      row["maneuver_result"],
      get_in(row, ["source_activity_context", "maneuver_result"])
    ]
    |> Enum.map(&ProviderResultValues.artifact_value(&1))
    |> Enum.find(&ProviderResultValues.artifact_string?(&1))
  end

  defp downlink_mb(row) do
    [
      row["source_estimated_throughput_mb"],
      row["required_downlink_mb"],
      get_in(row, ["source_activity_context", "estimated_throughput_mb"]),
      get_in(row, ["source_activity_context", "planned_estimated_throughput_mb"]),
      get_in(row, ["source_activity_context", "throughput_model", "required_downlink_mb"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  defp target_id(row) do
    source_context = Map.get(row, "source_activity_context", %{})

    [
      row["source_target_id"],
      ScoreTermIdentifiers.entity_id(row["source_target"], ["target_id", "id"]),
      get_in(row, ["source_activity_context", "target_id"]),
      ScoreTermIdentifiers.entity_id(source_context["target"], ["target_id", "id"])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  defp ground_station_id(row) do
    source_context = Map.get(row, "source_activity_context", %{})

    [
      row["source_ground_station_id"],
      ScoreTermIdentifiers.entity_id(row["source_ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      get_in(row, ["source_activity_context", "ground_station_id"]),
      get_in(row, ["source_activity_context", "station_id"]),
      ScoreTermIdentifiers.entity_id(source_context["ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(source_context["station"], [
        "ground_station_id",
        "station_id",
        "id"
      ])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  defp window_start_s(row) do
    [
      row["source_starts_at_s"],
      row["starts_at_s"],
      row["start_s"],
      get_in(row, ["source_activity_context", "starts_at_s"]),
      get_in(row, ["source_activity_context", "start_s"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  defp window_end_s(row) do
    [
      row["source_ends_at_s"],
      row["ends_at_s"],
      row["end_s"],
      get_in(row, ["source_activity_context", "ends_at_s"]),
      get_in(row, ["source_activity_context", "end_s"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  defp required_contacts(row) do
    [
      row["required_contacts"],
      row["required_contact_count"],
      get_in(row, ["source_activity_context", "required_contacts"]),
      get_in(row, ["source_activity_context", "required_contact_count"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) -> value
      _value -> 1
    end
  end

  defp planned_contacts(row) do
    [
      row["planned_contacts"],
      row["planned_contact_count"],
      get_in(row, ["source_activity_context", "planned_contacts"]),
      get_in(row, ["source_activity_context", "planned_contact_count"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) -> value
      _value -> 0
    end
  end
end
