defmodule Orbital.Timeline.Transitions.DiffRow do
  @moduledoc """
  Builds one timeline diff row (added, removed, changed or duplicate-identity) with its review and protection context.
  """

  @executed_statuses ~w(completed partial executed)
  @protected_approval_statuses ~w(approved auto_approvable locked)
  def build(timeline_id, rank, source_matches, replacement_matches)
      when is_list(source_matches) and is_list(replacement_matches) and
             (length(source_matches) > 1 or length(replacement_matches) > 1) do
    source_activity_ids = Enum.map(source_matches, & &1["activity_id"])
    replacement_activity_ids = Enum.map(replacement_matches, & &1["activity_id"])

    %{
      "id" => "timeline_diff:#{timeline_id}:duplicate_identity",
      "rank" => rank,
      "timeline_id" => timeline_id,
      "diff_status" => "changed",
      "changed_fields" => ["timeline_identity_collision"],
      "timeline_identity_collision" => true,
      "duplicate_timeline_identity_scope" =>
        duplicate_timeline_identity_scope(source_matches, replacement_matches),
      "source_duplicate_activity_count" => length(source_matches),
      "replacement_duplicate_activity_count" => length(replacement_matches),
      "source_duplicate_activity_ids" => source_activity_ids,
      "replacement_duplicate_activity_ids" => replacement_activity_ids,
      "source_duplicate_activities" => source_matches,
      "replacement_duplicate_activities" => replacement_matches,
      "scenario_id" => first_present(source_matches ++ replacement_matches, "scenario_id"),
      "source_activity_id" => List.first(source_activity_ids),
      "replacement_activity_id" => List.first(replacement_activity_ids),
      "source_activity_type" => first_present(source_matches, "activity_type"),
      "replacement_activity_type" => first_present(replacement_matches, "activity_type"),
      "source_spacecraft_id" => first_present(source_matches, "spacecraft_id"),
      "replacement_spacecraft_id" => first_present(replacement_matches, "spacecraft_id"),
      "source_ground_station_id" => first_present(source_matches, "ground_station_id"),
      "replacement_ground_station_id" => first_present(replacement_matches, "ground_station_id"),
      "source_target_id" => first_present(source_matches, "target_id"),
      "replacement_target_id" => first_present(replacement_matches, "target_id"),
      "source_source_window_id" => first_present(source_matches, "source_window_id"),
      "replacement_source_window_id" => first_present(replacement_matches, "source_window_id"),
      "requires_operator_review" => true,
      "required_operator_action" => "review_duplicate_timeline_identity",
      "reason" =>
        "timeline identity #{timeline_id} matches #{length(source_matches)} source and #{length(replacement_matches)} replacement activities",
      "source_timeline_identity" => first_present(source_matches, "timeline_identity"),
      "replacement_timeline_identity" => first_present(replacement_matches, "timeline_identity")
    }
    |> Map.merge(
      dependency(
        "source",
        first_row(source_matches)
      )
    )
    |> Map.merge(
      dependency(
        "replacement",
        first_row(replacement_matches)
      )
    )
    |> Map.merge(
      schedule(
        "source",
        first_row(source_matches)
      )
    )
    |> Map.merge(
      schedule(
        "replacement",
        first_row(replacement_matches)
      )
    )
    |> Map.merge(
      protection(
        "source",
        first_row(source_matches)
      )
    )
    |> Map.merge(
      protection(
        "replacement",
        first_row(replacement_matches)
      )
    )
    |> Orbital.Artifact.Encoding.compact_map()
  end

  def build(timeline_id, rank, [], [replacement]) do
    {required_operator_action, reason} = added_activity_review(replacement)

    %{
      "id" => "timeline_diff:#{timeline_id}",
      "rank" => rank,
      "timeline_id" => timeline_id,
      "diff_status" => "added",
      "replacement_activity_id" => replacement["activity_id"],
      "replacement_activity_type" => replacement["activity_type"],
      "replacement_spacecraft_id" => replacement["spacecraft_id"],
      "replacement_ground_station_id" => replacement["ground_station_id"],
      "replacement_target_id" => replacement["target_id"],
      "replacement_source_window_id" => replacement["source_window_id"],
      "scenario_id" => replacement["scenario_id"],
      "replacement_starts_at_s" => replacement["starts_at_s"],
      "replacement_ends_at_s" => replacement["ends_at_s"],
      "replacement_status" => replacement["status"],
      "replacement_approval_status" => replacement["approval_status"],
      "replacement_locked" => replacement["locked"],
      "status_transition" =>
        Orbital.Timeline.Transitions.Transition.status_transition(nil, replacement),
      "approval_transition" =>
        Orbital.Timeline.Transitions.Transition.approval_transition(nil, replacement),
      "changed_fields" => ["timeline_presence"],
      "requires_operator_review" => true,
      "required_operator_action" => required_operator_action,
      "reason" => reason,
      "replacement_activity_context" => diff_activity_context(replacement),
      "replacement_timeline_identity" => replacement["timeline_identity"]
    }
    |> Map.merge(
      dependency(
        "replacement",
        replacement
      )
    )
    |> Map.merge(schedule("replacement", replacement))
    |> Map.merge(protection("replacement", replacement))
    |> Map.merge(
      invalid_input(
        "replacement",
        replacement
      )
    )
    |> Orbital.Artifact.Encoding.compact_map()
  end

  def build(timeline_id, rank, [source], []) do
    {required_operator_action, reason} = removed_activity_review(source)

    %{
      "id" => "timeline_diff:#{timeline_id}",
      "rank" => rank,
      "timeline_id" => timeline_id,
      "diff_status" => "removed",
      "source_activity_id" => source["activity_id"],
      "source_activity_type" => source["activity_type"],
      "source_spacecraft_id" => source["spacecraft_id"],
      "source_ground_station_id" => source["ground_station_id"],
      "source_target_id" => source["target_id"],
      "source_source_window_id" => source["source_window_id"],
      "scenario_id" => source["scenario_id"],
      "source_starts_at_s" => source["starts_at_s"],
      "source_ends_at_s" => source["ends_at_s"],
      "source_status" => source["status"],
      "source_approval_status" => source["approval_status"],
      "source_locked" => source["locked"],
      "status_transition" =>
        Orbital.Timeline.Transitions.Transition.status_transition(source, nil),
      "approval_transition" =>
        Orbital.Timeline.Transitions.Transition.approval_transition(source, nil),
      "changed_fields" => ["timeline_presence"],
      "requires_operator_review" => true,
      "required_operator_action" => required_operator_action,
      "reason" => reason,
      "source_activity_context" => diff_activity_context(source),
      "source_timeline_identity" => source["timeline_identity"]
    }
    |> Map.merge(dependency("source", source))
    |> Map.merge(schedule("source", source))
    |> Map.merge(protection("source", source))
    |> Map.merge(invalid_input("source", source))
    |> Orbital.Artifact.Encoding.compact_map()
  end

  def build(timeline_id, rank, [source], [replacement]) do
    changed_fields = Orbital.Activity.Timeline.Rows.changed_fields(source, replacement)
    diff_status = if changed_fields == [], do: "unchanged", else: "changed"

    status_transition =
      Orbital.Timeline.Transitions.Transition.status_transition(source, replacement)

    approval_transition =
      Orbital.Timeline.Transitions.Transition.approval_transition(source, replacement)

    integrity_review? =
      Orbital.Activity.Timeline.Rows.integrity_review?(source) or
        Orbital.Activity.Timeline.Rows.integrity_review?(replacement)

    helper_application? =
      not Orbital.Activity.Timeline.Rows.preservation_sensitive_source?(source) and
        safe_transition_application_provenance?(
          replacement,
          status_transition,
          approval_transition,
          changed_fields
        )

    requires_review =
      integrity_review? or
        (diff_status == "changed" and
           not helper_application? and
           (Orbital.Activity.Timeline.Rows.review_significant_change?(changed_fields) or
              Orbital.Activity.Timeline.Rows.preservation_sensitive_source?(source)))

    {required_operator_action, reason} =
      if integrity_review? do
        {"review_timeline_integrity", diff_timeline_integrity_reason(source, replacement)}
      else
        changed_activity_review(
          diff_status,
          requires_review,
          source,
          replacement,
          changed_fields
        )
      end

    %{
      "id" => "timeline_diff:#{timeline_id}",
      "rank" => rank,
      "timeline_id" => timeline_id,
      "diff_status" => diff_status,
      "source_activity_id" => source["activity_id"],
      "replacement_activity_id" => replacement["activity_id"],
      "source_activity_type" => source["activity_type"],
      "replacement_activity_type" => replacement["activity_type"],
      "source_spacecraft_id" => source["spacecraft_id"],
      "replacement_spacecraft_id" => replacement["spacecraft_id"],
      "source_ground_station_id" => source["ground_station_id"],
      "replacement_ground_station_id" => replacement["ground_station_id"],
      "source_target_id" => source["target_id"],
      "replacement_target_id" => replacement["target_id"],
      "source_source_window_id" => source["source_window_id"],
      "replacement_source_window_id" => replacement["source_window_id"],
      "scenario_id" => replacement["scenario_id"] || source["scenario_id"],
      "source_starts_at_s" => source["starts_at_s"],
      "source_ends_at_s" => source["ends_at_s"],
      "replacement_starts_at_s" => replacement["starts_at_s"],
      "replacement_ends_at_s" => replacement["ends_at_s"],
      "start_delta_s" =>
        Orbital.Activity.Timeline.Normalize.delta(
          replacement["starts_at_s"],
          source["starts_at_s"]
        ),
      "end_delta_s" =>
        Orbital.Activity.Timeline.Normalize.delta(replacement["ends_at_s"], source["ends_at_s"]),
      "source_status" => source["status"],
      "replacement_status" => replacement["status"],
      "source_approval_status" => source["approval_status"],
      "replacement_approval_status" => replacement["approval_status"],
      "source_locked" => source["locked"],
      "replacement_locked" => replacement["locked"],
      "status_transition" => status_transition,
      "approval_transition" => approval_transition,
      "changed_fields" => changed_fields,
      "requires_operator_review" => requires_review,
      "required_operator_action" => required_operator_action,
      "reason" => reason,
      "operator_action_reason" =>
        diff_transition_operator_action_reason(status_transition, approval_transition),
      "source_activity_context" => diff_activity_context(source),
      "replacement_activity_context" => diff_activity_context(replacement),
      "source_timeline_identity" => source["timeline_identity"],
      "replacement_timeline_identity" => replacement["timeline_identity"]
    }
    |> Map.merge(dependency("source", source))
    |> Map.merge(
      dependency(
        "replacement",
        replacement
      )
    )
    |> Map.merge(schedule("source", source))
    |> Map.merge(schedule("replacement", replacement))
    |> Map.merge(protection("source", source))
    |> Map.merge(protection("replacement", replacement))
    |> Map.merge(invalid_input("source", source))
    |> Map.merge(
      invalid_input(
        "replacement",
        replacement
      )
    )
    |> Orbital.Artifact.Encoding.compact_map()
  end

  defp added_activity_review(%{"invalid_activity_input" => true} = replacement) do
    {
      "review_invalid_activity_input",
      "replacement timeline includes invalid activity input #{replacement["activity_id"]}: #{replacement["invalid_activity_input_reason"]}"
    }
  end

  defp added_activity_review(replacement) do
    {
      "review_added_activity",
      "replacement timeline adds activity #{replacement["activity_id"]}"
    }
  end

  defp removed_activity_review(%{"invalid_activity_input" => true} = source) do
    {
      "review_invalid_activity_input",
      "source timeline includes invalid activity input #{source["activity_id"]}: #{source["invalid_activity_input_reason"]}"
    }
  end

  defp removed_activity_review(%{"status" => status} = source)
       when status in @executed_statuses do
    {
      "review_removed_executed_activity",
      "replacement timeline removes executed activity #{source["activity_id"]}"
    }
  end

  defp removed_activity_review(source) do
    cond do
      source["locked"] ->
        {
          "review_removed_protected_activity",
          "replacement timeline removes locked activity #{source["activity_id"]}"
        }

      source["approval_status"] in @protected_approval_statuses ->
        {
          "review_removed_protected_activity",
          "replacement timeline removes approved activity #{source["activity_id"]}"
        }

      true ->
        {
          "review_removed_activity",
          "replacement timeline removes activity #{source["activity_id"]}"
        }
    end
  end

  defp changed_activity_review(
         "unchanged",
         _requires_review,
         source,
         replacement,
         changed_fields
       ) do
    {
      required_operator_action(
        "unchanged",
        false
      ),
      reason(
        "unchanged",
        source,
        replacement,
        changed_fields
      )
    }
  end

  defp changed_activity_review(
         "changed",
         true,
         %{"status" => status} = source,
         _replacement,
         changed_fields
       )
       when status in @executed_statuses do
    {
      "review_changed_executed_activity",
      "replacement timeline changes executed activity #{source["activity_id"]}: #{Enum.join(changed_fields, ",")}"
    }
  end

  defp changed_activity_review("changed", true, source, replacement, changed_fields) do
    cond do
      source["locked"] ->
        {
          "review_changed_protected_activity",
          "replacement timeline changes locked activity #{source["activity_id"]}: #{Enum.join(changed_fields, ",")}"
        }

      Orbital.Activity.Timeline.Rows.approval_protected?(source) ->
        {
          "review_changed_protected_activity",
          "replacement timeline changes approved activity #{source["activity_id"]}: #{Enum.join(changed_fields, ",")}"
        }

      true ->
        {
          required_operator_action(
            "changed",
            true
          ),
          reason(
            "changed",
            source,
            replacement,
            changed_fields
          )
        }
    end
  end

  defp changed_activity_review("changed", false, source, replacement, changed_fields) do
    {
      required_operator_action("changed", false),
      reason(
        "changed",
        source,
        replacement,
        changed_fields
      )
    }
  end

  defp safe_transition_application_provenance?(
         replacement,
         status_transition,
         approval_transition,
         changed_fields
       ) do
    case transition_application_provenance_from_activity(replacement) do
      %{"helper" => "transition_activity_status"} = provenance ->
        safe_transition_application_provenance_field?(
          provenance,
          "status",
          status_transition,
          changed_fields
        )

      %{"helper" => "transition_activity_approval_status"} = provenance ->
        safe_transition_application_provenance_field?(
          provenance,
          "approval_status",
          approval_transition,
          changed_fields
        )

      %{"helper" => "apply_lifecycle_event"} = provenance ->
        safe_lifecycle_event_transition_application_provenance?(
          provenance,
          status_transition,
          approval_transition,
          changed_fields
        )

      _other ->
        false
    end
  end

  defp safe_transition_application_provenance_field?(
         provenance,
         field,
         transition,
         changed_fields
       )
       when is_map(transition) do
    changed_fields == [field] and
      safe_transition_application_provenance_values?(provenance, field, transition)
  end

  defp safe_transition_application_provenance_field?(
         _provenance,
         _field,
         _transition,
         _changed_fields
       ),
       do: false

  defp safe_transition_application_provenance_values?(
         provenance,
         field,
         transition
       )
       when is_map(transition) do
    provenance["field"] == field and
      provenance["transition_type"] == transition["transition_type"] and
      provenance["from"] == transition["from"] and
      provenance["to"] == transition["to"] and
      provenance["transition_category"] == transition["transition_category"] and
      provenance["operator_action_reason"] == transition["operator_action_reason"] and
      provenance["requires_operator_review"] == false and
      transition["requires_operator_review"] == false
  end

  defp safe_lifecycle_event_transition_application_provenance?(
         provenance,
         status_transition,
         approval_transition,
         changed_fields
       ) do
    not Orbital.Activity.Timeline.Lifecycle.TransitionReviewPolicy.requires_operator_review?(
      status_transition
    ) and
      not Orbital.Activity.Timeline.Lifecycle.TransitionReviewPolicy.requires_operator_review?(
        approval_transition
      ) and
      lifecycle_event_provenance_matches_transition?(
        provenance,
        status_transition,
        approval_transition,
        changed_fields
      )
  end

  defp lifecycle_event_provenance_matches_transition?(
         provenance,
         %{} = status_transition,
         _approval_transition,
         changed_fields
       ) do
    changed_fields == ["status"] and
      safe_transition_application_provenance_values?(
        provenance,
        "status",
        status_transition
      )
  end

  defp lifecycle_event_provenance_matches_transition?(
         provenance,
         _status_transition,
         %{} = approval_transition,
         changed_fields
       ) do
    changed_fields == ["approval_status"] and
      safe_transition_application_provenance_values?(
        provenance,
        "approval_status",
        approval_transition
      )
  end

  defp lifecycle_event_provenance_matches_transition?(
         provenance,
         nil,
         nil,
         changed_fields
       ) do
    changed_fields == [] and
      provenance["field"] == "lifecycle_event" and
      provenance["requires_operator_review"] == false
  end

  defp transition_application_provenance_from_activity(%{
         "transition_application_provenance" => %{} = provenance
       }),
       do: provenance

  defp transition_application_provenance_from_activity(%{
         "activity_context" => %{"transition_application_provenance" => %{} = provenance}
       }),
       do: provenance

  defp transition_application_provenance_from_activity(_activity), do: nil

  defp diff_transition_operator_action_reason(
         %{"requires_operator_review" => true, "operator_action_reason" => reason},
         _approval_transition
       )
       when is_binary(reason) and reason != "",
       do: reason

  defp diff_transition_operator_action_reason(
         _status_transition,
         %{"requires_operator_review" => true, "operator_action_reason" => reason}
       )
       when is_binary(reason) and reason != "",
       do: reason

  defp diff_transition_operator_action_reason(
         _status_transition,
         _approval_transition
       ),
       do: nil

  def put_transition_decision(row) do
    {decision, reason} = transition_decision_for_diff_row(row)

    row
    |> Map.put("transition_decision", decision)
    |> Map.put("transition_decision_reason", reason)
  end

  defp diff_timeline_integrity_reason(source, replacement) do
    source? = Orbital.Activity.Timeline.Rows.integrity_review?(source)

    replacement? =
      Orbital.Activity.Timeline.Rows.integrity_review?(replacement)

    cond do
      source? and replacement? ->
        "source and replacement timeline activities require integrity review"

      source? ->
        "source timeline activity requires integrity review"

      replacement? ->
        "replacement timeline activity requires integrity review"
    end
  end

  defp transition_decision_for_diff_row(%{
         "diff_status" => "unchanged",
         "requires_operator_review" => false
       }) do
    {"none", "timeline_unchanged"}
  end

  defp transition_decision_for_diff_row(%{
         "diff_status" => diff_status,
         "source_protection_decision" => %{"protection_decision" => "preserve"} = protection
       })
       when diff_status in ["changed", "removed"] do
    {"preserve_source", Map.get(protection, "reason", "source_activity_requires_preservation")}
  end

  defp transition_decision_for_diff_row(%{"requires_operator_review" => true} = row) do
    {"review", row["operator_action_reason"] || row["reason"] || "operator_review_required"}
  end

  defp transition_decision_for_diff_row(%{"diff_status" => "changed"} = row) do
    {"record", row["operator_action_reason"] || row["reason"] || "record_timeline_change"}
  end

  defp transition_decision_for_diff_row(row) do
    {"review", row["operator_action_reason"] || row["reason"] || "operator_review_required"}
  end

  defp diff_activity_context(row) do
    Map.get(row, "activity_context") ||
      row
      |> Map.put("id", row["activity_id"])
      |> Orbital.Activity.Timeline.Normalize.activity_context()
  end

  defp first_row([row | _rows]), do: row
  defp first_row([]), do: %{}

  defp first_present(rows, field) do
    Enum.find_value(rows, &Map.get(&1, field))
  end

  defp duplicate_timeline_identity_scope(source_matches, replacement_matches) do
    case {length(source_matches) > 1, length(replacement_matches) > 1} do
      {true, true} -> "source_and_replacement"
      {true, false} -> "source"
      {false, true} -> "replacement"
      {false, false} -> "none"
    end
  end

  defp invalid_input(_prefix, row) when row == %{}, do: %{}

  defp invalid_input(prefix, %{"invalid_activity_input" => true} = row) do
    %{
      "#{prefix}_invalid_activity_input" => true,
      "#{prefix}_invalid_activity_input_reason" => row["invalid_activity_input_reason"],
      "#{prefix}_activity" => row["source_activity"]
    }
  end

  defp invalid_input(_prefix, _row), do: %{}
  defp required_operator_action("unchanged", _requires_review), do: "none"
  defp required_operator_action("changed", true), do: "review_timeline_change"
  defp required_operator_action("changed", false), do: "record_timeline_change"

  defp reason("unchanged", source, _replacement, _changed_fields),
    do: "timeline activity #{source["activity_id"]} is unchanged"

  defp reason("changed", source, replacement, changed_fields) do
    "timeline activity #{source["activity_id"]} changes to #{replacement["activity_id"]}: #{Enum.join(changed_fields, ",")}"
  end

  defp protection(_prefix, nil), do: %{}
  defp protection(_prefix, row) when row == %{}, do: %{}

  defp protection(prefix, row) do
    decision =
      row
      |> Map.put("id", row["activity_id"])
      |> Orbital.Activity.Timeline.Preservation.protection_decision()

    %{
      "#{prefix}_protection_decision" => decision,
      "#{prefix}_protection_category" => decision["protection_category"],
      "#{prefix}_protection_reason" => decision["reason"]
    }
  end

  defp dependency(prefix, row) do
    %{
      "#{prefix}_dependency_activity_ids" => row["dependency_activity_ids"],
      "#{prefix}_dependency_timeline_ids" => row["dependency_timeline_ids"],
      "#{prefix}_timeline_integrity_status" => row["timeline_integrity_status"],
      "#{prefix}_timeline_integrity_issue_count" => row["timeline_integrity_issue_count"],
      "#{prefix}_timeline_integrity_issue_types" => row["timeline_integrity_issue_types"],
      "#{prefix}_timeline_integrity_issues" => row["timeline_integrity_issues"],
      "#{prefix}_missing_dependency_activity_ids" => row["missing_dependency_activity_ids"],
      "#{prefix}_missing_dependency_timeline_ids" => row["missing_dependency_timeline_ids"],
      "#{prefix}_self_dependency_activity_ids" => row["self_dependency_activity_ids"],
      "#{prefix}_self_dependency_timeline_ids" => row["self_dependency_timeline_ids"],
      "#{prefix}_dependency_cycle_activity_ids" => row["dependency_cycle_activity_ids"],
      "#{prefix}_dependency_cycle_timeline_ids" => row["dependency_cycle_timeline_ids"],
      "#{prefix}_dependency_order_violation_activity_ids" =>
        row["dependency_order_violation_activity_ids"],
      "#{prefix}_dependency_order_violation_timeline_ids" =>
        row["dependency_order_violation_timeline_ids"],
      "#{prefix}_exclusive_with_activity_ids" => row["exclusive_with_activity_ids"],
      "#{prefix}_exclusive_with_timeline_ids" => row["exclusive_with_timeline_ids"],
      "#{prefix}_exclusivity_violation_activity_ids" => row["exclusivity_violation_activity_ids"],
      "#{prefix}_exclusivity_violation_timeline_ids" => row["exclusivity_violation_timeline_ids"],
      "#{prefix}_exclusivity_violation_group" => row["exclusivity_violation_group"]
    }
  end

  defp schedule(prefix, row) do
    %{
      "#{prefix}_allow_overlap" => row["allow_overlap"]
    }
  end
end
