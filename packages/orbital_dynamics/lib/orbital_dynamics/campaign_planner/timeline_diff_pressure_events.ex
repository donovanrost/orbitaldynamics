defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffPressureEvents do
  @moduledoc """
  Derives pressure events and branches from timeline-diff review rows.
  """

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    ScalarValues,
    TimelineDiffFields,
    ValueEncoding
  }

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCollectionLatency, as: Latency
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffCommandFeedbackEvents, as: Command
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactCommandIdentity, as: Identity
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffContactFeedbackEvents, as: Contact
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffDownlinkFeedbackEvents, as: Downlink
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffLinkQuality, as: LinkQuality
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffManeuverFeedbackEvents, as: Maneuver
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffObservationFeedbackEvents, as: Observation
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffRemovedFeedbackEvents, as: Removed
  alias OrbitalDynamics.CampaignPlanner.TimelineDiffResourceEvents, as: Resources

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
    events = primary_events(row, source_path, policy)

    (events ++ application_pressure_events(row, source_path))
    |> Enum.map(&Map.merge(&1, application_context(row)))
    |> Enum.map(&Encoding.compact_map(&1))
  end

  # The first matching activity family decides the primary events; each family then appends
  # the secondary evidence families it can carry, in a fixed order.
  defp primary_events(row, sp, policy) do
    cond do
      Removed.pressure_row?(row) ->
        Removed.events(row, sp)

      Downlink.pressure_row?(row) ->
        [Downlink.event(row, sp)] ++ contact_link_tail(row, sp, policy)

      Contact.pressure_row?(row) ->
        [Contact.event(row, sp)] ++ contact_link_tail(row, sp, policy)

      Observation.pressure_row?(row, policy) ->
        Observation.events(row, sp, policy) ++
          Resources.timeline_diff_changed_resource_identity_events(row, sp) ++
          Latency.timeline_diff_changed_collection_latency_events(row, sp) ++
          resource_tail(row, sp, policy)

      Command.pressure_row?(row) ->
        [Command.event(row, sp)] ++
          Identity.timeline_diff_changed_command_identity_events(row, sp) ++
          Resources.timeline_diff_changed_resource_identity_events(row, sp) ++
          resource_tail(row, sp, policy)

      Maneuver.pressure_row?(row) ->
        Maneuver.events(row, sp) ++
          Resources.timeline_diff_changed_resource_identity_events(row, sp) ++
          resource_tail(row, sp, policy)

      Resources.timeline_diff_changed_resource_margin_pressure_row?(row, policy) ->
        Resources.timeline_diff_changed_resource_margin_events(row, sp, policy)

      Resources.timeline_diff_changed_resource_availability_pressure_row?(row) ->
        Resources.timeline_diff_changed_resource_availability_events(row, sp)

      Identity.timeline_diff_changed_command_identity_pressure_row?(row) ->
        Identity.timeline_diff_changed_command_identity_events(row, sp) ++
          Resources.timeline_diff_changed_resource_identity_events(row, sp)

      Resources.timeline_diff_changed_resource_identity_pressure_row?(row) ->
        Resources.timeline_diff_changed_resource_identity_events(row, sp)

      Resources.timeline_diff_changed_station_throughput_pressure_row?(row, policy) ->
        Resources.timeline_diff_changed_station_throughput_events(row, sp, policy)

      LinkQuality.timeline_diff_changed_link_quality_pressure_row?(row) ->
        LinkQuality.timeline_diff_changed_link_quality_events(row, sp)

      Identity.timeline_diff_changed_contact_identity_pressure_row?(row) ->
        Identity.timeline_diff_changed_contact_identity_events(row, sp)

      Latency.timeline_diff_changed_collection_latency_pressure_row?(row) ->
        Latency.timeline_diff_changed_collection_latency_events(row, sp)

      true ->
        []
    end
  end

  defp contact_link_tail(row, sp, policy) do
    Identity.timeline_diff_changed_contact_identity_events(row, sp) ++
      Resources.timeline_diff_changed_resource_identity_events(row, sp) ++
      Resources.timeline_diff_changed_station_throughput_events(row, sp, policy) ++
      LinkQuality.timeline_diff_changed_link_quality_events(row, sp) ++
      Latency.timeline_diff_changed_collection_latency_events(row, sp) ++
      resource_tail(row, sp, policy)
  end

  defp resource_tail(row, sp, policy) do
    Resources.timeline_diff_changed_resource_margin_events(row, sp, policy) ++
      Resources.timeline_diff_changed_resource_availability_events(row, sp)
  end

  defp application_pressure_events(row, source_path) do
    if application_pressure_row?(row) do
      activity_id =
        row["activity_id"] || row["source_activity_id"] || row["replacement_activity_id"] ||
          get_in(row, ["selected_activity", "activity_id"])

      [
        %{
          "type" => "timeline_transition_application_pressure",
          "activity_id" => activity_id,
          "timeline_id" => row["timeline_id"],
          "application_status" => row["application_status"],
          "transition_decision" => row["transition_decision"],
          "required_operator_action" => row["required_operator_action"],
          "operator_action_reason" => row["operator_action_reason"],
          "feedback_source" => source_path,
          "feedback_scope" => "timeline_transition_application",
          "feedback_key" => activity_id || row["timeline_id"],
          "trust_boundary" => TimelineDiffFields.trust_boundary(row),
          "derivation_reasons" => ["timeline_transition_application_pressure"]
        }
      ]
    else
      []
    end
  end

  defp application_pressure_row?(row) do
    is_map(row["source_timeline_application"]) and
      (row["application_status"] in [
         "operator_review_required",
         "source_preserved_pending_review",
         "withheld_review"
       ] or
         row["transition_decision"] in ["review", "preserve_source", "withhold"] or
         row["required_operator_action"] not in [nil, "", "none"] or
         row["timeline_identity_collision"] == true or
         positive_count?(row["source_duplicate_activity_count"]) or
         positive_count?(row["replacement_duplicate_activity_count"]) or
         nonempty_pressure_value?(row["source_duplicate_activity_ids"]) or
         nonempty_pressure_value?(row["replacement_duplicate_activity_ids"]))
  end

  defp positive_count?(value) do
    case ScalarValues.numeric_or_nil(value) do
      count when is_number(count) -> count > 0
      _count -> false
    end
  end

  defp nonempty_pressure_value?(value) when is_list(value), do: value != []
  defp nonempty_pressure_value?(%{} = value), do: map_size(value) > 0
  defp nonempty_pressure_value?(_value), do: false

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
