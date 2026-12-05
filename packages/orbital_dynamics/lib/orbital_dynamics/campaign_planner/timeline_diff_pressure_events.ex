defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffPressureEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatencyEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCommandFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffDownlinkFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffManeuverFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffRemovedFeedbackEvents
  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactCommandIdentityEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQualityEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffResourceIdentityEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffResourcePressureEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStationThroughputEvents
  alias OrbitalDynamics.CampaignPlanner.TimelineTransitionApplicationPressureEvents

  def pressure_branch(row, source_path, index, policy) do
    row = normalize_pressure_row(row)

    row
    |> pressure_events(source_path, policy)
    |> Enum.map(fn event ->
      status = row["diff_status"] || "review"

      identity =
        row["source_activity_id"] || row["timeline_id"] || event["target_id"] || event["type"] ||
          index

      %{
        "id" =>
          "derived_timeline_diff_#{ValueEncoding.branch_id_fragment(status)}_#{ValueEncoding.branch_id_fragment(identity)}",
        "label" => "Derived timeline diff #{status} #{identity}",
        "events" => [event],
        "metadata" =>
          %{
            "derived_source" => source_path,
            "timeline_id" => row["timeline_id"],
            "diff_status" => row["diff_status"],
            "application_status" => row["application_status"],
            "selected_activity_source" => row["selected_activity_source"]
          }
          |> Encoding.compact_map()
      }
    end)
  end

  def pressure_events(row, source_path, policy) do
    events =
      cond do
        TimelineDiffRemovedFeedbackEvents.pressure_row?(row) ->
          TimelineDiffRemovedFeedbackEvents.events(row, source_path)

        TimelineDiffDownlinkFeedbackEvents.pressure_row?(row) ->
          [TimelineDiffDownlinkFeedbackEvents.event(row, source_path)] ++
            TimelineDiffContactCommandIdentityEvents.timeline_diff_changed_contact_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffStationThroughputEvents.timeline_diff_changed_station_throughput_events(
              row,
              source_path,
              policy
            ) ++
            TimelineDiffLinkQualityEvents.timeline_diff_changed_link_quality_events(
              row,
              source_path
            ) ++
            TimelineDiffCollectionLatencyEvents.timeline_diff_changed_collection_latency_events(
              row,
              source_path
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_margin_events(
              row,
              source_path,
              policy
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_availability_events(
              row,
              source_path
            )

        TimelineDiffContactFeedbackEvents.pressure_row?(row) ->
          [TimelineDiffContactFeedbackEvents.event(row, source_path)] ++
            TimelineDiffContactCommandIdentityEvents.timeline_diff_changed_contact_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffStationThroughputEvents.timeline_diff_changed_station_throughput_events(
              row,
              source_path,
              policy
            ) ++
            TimelineDiffLinkQualityEvents.timeline_diff_changed_link_quality_events(
              row,
              source_path
            ) ++
            TimelineDiffCollectionLatencyEvents.timeline_diff_changed_collection_latency_events(
              row,
              source_path
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_margin_events(
              row,
              source_path,
              policy
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_availability_events(
              row,
              source_path
            )

        TimelineDiffObservationFeedbackEvents.pressure_row?(row, policy) ->
          TimelineDiffObservationFeedbackEvents.events(
            row,
            source_path,
            policy
          ) ++
            TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffCollectionLatencyEvents.timeline_diff_changed_collection_latency_events(
              row,
              source_path
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_margin_events(
              row,
              source_path,
              policy
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_availability_events(
              row,
              source_path
            )

        TimelineDiffCommandFeedbackEvents.pressure_row?(row) ->
          [TimelineDiffCommandFeedbackEvents.event(row, source_path)] ++
            TimelineDiffContactCommandIdentityEvents.timeline_diff_changed_command_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_margin_events(
              row,
              source_path,
              policy
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_availability_events(
              row,
              source_path
            )

        TimelineDiffManeuverFeedbackEvents.pressure_row?(row) ->
          TimelineDiffManeuverFeedbackEvents.events(row, source_path) ++
            TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_events(
              row,
              source_path
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_margin_events(
              row,
              source_path,
              policy
            ) ++
            TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_availability_events(
              row,
              source_path
            )

        TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_margin_pressure_row?(
          row,
          policy
        ) ->
          TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_margin_events(
            row,
            source_path,
            policy
          )

        TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_availability_pressure_row?(
          row
        ) ->
          TimelineDiffResourcePressureEvents.timeline_diff_changed_resource_availability_events(
            row,
            source_path
          )

        TimelineDiffContactCommandIdentityEvents.timeline_diff_changed_command_identity_pressure_row?(
          row
        ) ->
          TimelineDiffContactCommandIdentityEvents.timeline_diff_changed_command_identity_events(
            row,
            source_path
          ) ++
            TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_events(
              row,
              source_path
            )

        TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_pressure_row?(
          row
        ) ->
          TimelineDiffResourceIdentityEvents.timeline_diff_changed_resource_identity_events(
            row,
            source_path
          )

        TimelineDiffStationThroughputEvents.timeline_diff_changed_station_throughput_pressure_row?(
          row,
          policy
        ) ->
          TimelineDiffStationThroughputEvents.timeline_diff_changed_station_throughput_events(
            row,
            source_path,
            policy
          )

        TimelineDiffLinkQualityEvents.timeline_diff_changed_link_quality_pressure_row?(row) ->
          TimelineDiffLinkQualityEvents.timeline_diff_changed_link_quality_events(
            row,
            source_path
          )

        TimelineDiffContactCommandIdentityEvents.timeline_diff_changed_contact_identity_pressure_row?(
          row
        ) ->
          TimelineDiffContactCommandIdentityEvents.timeline_diff_changed_contact_identity_events(
            row,
            source_path
          )

        TimelineDiffCollectionLatencyEvents.timeline_diff_changed_collection_latency_pressure_row?(
          row
        ) ->
          TimelineDiffCollectionLatencyEvents.timeline_diff_changed_collection_latency_events(
            row,
            source_path
          )

        true ->
          []
      end

    (events ++
       TimelineTransitionApplicationPressureEvents.timeline_transition_application_pressure_events(
         row,
         source_path
       ))
    |> Enum.map(&Map.merge(&1, application_context(row)))
    |> Enum.map(&Encoding.compact_map(&1))
  end

  defp normalize_pressure_row(row) do
    row
    |> normalize_pressure_field("diff_status")
    |> normalize_pressure_field("source_status")
    |> normalize_pressure_field("replacement_status")
    |> normalize_pressure_field("source_activity_type")
    |> normalize_pressure_field("replacement_activity_type")
    |> normalize_pressure_field("source_direction")
    |> normalize_pressure_field("replacement_direction")
    |> normalize_changed_fields()
    |> normalize_activity_context("source_activity_context")
    |> normalize_activity_context("replacement_activity_context")
  end

  defp normalize_pressure_field(row, field) do
    case Map.get(row, field) do
      value when value in [nil, ""] -> row
      value -> Map.put(row, field, ScalarValues.normalized_status_token(value))
    end
  end

  defp normalize_changed_fields(%{"changed_fields" => fields} = row)
       when is_list(fields) do
    fields =
      fields
      |> Enum.map(&ScalarValues.normalized_status_token(&1))
      |> Enum.reject(&(&1 in [nil, ""]))

    Map.put(row, "changed_fields", fields)
  end

  defp normalize_changed_fields(row), do: row

  defp normalize_activity_context(row, field) do
    case Map.get(row, field) do
      %{} = context ->
        context =
          context
          |> Encoding.stringify_keys()
          |> normalize_pressure_field("type")
          |> normalize_pressure_field("activity_type")
          |> normalize_pressure_field("direction")
          |> normalize_pressure_field("status")

        Map.put(row, field, context)

      _context ->
        row
    end
  end

  defp application_context(row) do
    %{
      "approval_status" => row["approval_status"],
      "application_status" => row["application_status"],
      "selected_activity_source" => row["selected_activity_source"],
      "selected_activity" => row["selected_activity"],
      "source_timeline_application" => row["source_timeline_application"],
      "timeline_identity_collision" => row["timeline_identity_collision"],
      "duplicate_timeline_identity_scope" => row["duplicate_timeline_identity_scope"],
      "source_duplicate_activity_count" => row["source_duplicate_activity_count"],
      "replacement_duplicate_activity_count" => row["replacement_duplicate_activity_count"],
      "source_duplicate_activity_ids" => row["source_duplicate_activity_ids"],
      "replacement_duplicate_activity_ids" => row["replacement_duplicate_activity_ids"],
      "source_duplicate_activities" => row["source_duplicate_activities"],
      "replacement_duplicate_activities" => row["replacement_duplicate_activities"],
      "policy_classification" => row["policy_classification"],
      "policy_bundle_id" => row["policy_bundle_id"],
      "source_policy_decision" => row["source_policy_decision"],
      "approval_requirements" => row["approval_requirements"],
      "approval_rule_matches" => row["approval_rule_matches"]
    }
    |> Encoding.compact_map()
  end
end
