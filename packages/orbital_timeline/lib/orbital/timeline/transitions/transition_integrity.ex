defmodule Orbital.Timeline.Transitions.TransitionIntegrity do
  @moduledoc """
  Gates transition applications on timeline integrity of the selected activities.
  """

  def gate_single(
        %{"selected_activity" => %{} = selected_activity} = application,
        opts
      ) do
    [selected_activity]
    |> Orbital.Timeline.Transitions.TransitionApplication.annotate_transition_selected_activities(
      opts
    )
    |> case do
      [%{} = selected_with_integrity] ->
        application
        |> Map.put("selected_activity", selected_with_integrity)
        |> gate_application(selected_with_integrity)

      _other ->
        application
    end
  end

  def gate_single(
        application,
        _opts
      ),
      do: application

  def put_batch(
        applications,
        selected_activities
      ) do
    selected_by_timeline_id = Map.new(selected_activities, &{&1["timeline_id"], &1})

    Enum.map(applications, fn application ->
      case Map.get(application, "selected_activity") do
        %{} = selected ->
          case Map.get(selected_by_timeline_id, selected["timeline_id"]) do
            nil ->
              application

            selected_with_integrity ->
              application
              |> Map.put("selected_activity", selected_with_integrity)
              |> gate_application(selected_with_integrity)
          end

        _other ->
          application
      end
    end)
  end

  defp gate_application(
         application,
         selected_activity
       ) do
    if Orbital.Activity.Timeline.Rows.integrity_review?(selected_activity) do
      issue_types =
        Orbital.Activity.Timeline.Normalize.list_value(
          selected_activity,
          "timeline_integrity_issue_types"
        )

      application
      |> Map.put("requires_operator_review", true)
      |> put_selected_integrity_review_action()
      |> put_selected_integrity_application_status()
      |> Map.merge(context(selected_activity))
      |> Map.update("reason", reason(issue_types), fn reason ->
        if reason in [nil, "no_timeline_change"],
          do: reason(issue_types),
          else: reason
      end)
      |> Orbital.Artifact.Encoding.compact_map()
    else
      application
    end
  end

  defp context(selected_activity) do
    %{
      "selected_timeline_integrity_status" => selected_activity["timeline_integrity_status"],
      "selected_timeline_integrity_issue_count" =>
        selected_activity["timeline_integrity_issue_count"],
      "selected_timeline_integrity_issue_types" =>
        Orbital.Activity.Timeline.Normalize.list_value(
          selected_activity,
          "timeline_integrity_issue_types"
        ),
      "selected_timeline_integrity_issues" => selected_activity["timeline_integrity_issues"],
      "selected_missing_dependency_activity_ids" =>
        selected_activity["missing_dependency_activity_ids"],
      "selected_missing_dependency_timeline_ids" =>
        selected_activity["missing_dependency_timeline_ids"],
      "selected_self_dependency_activity_ids" =>
        selected_activity["self_dependency_activity_ids"],
      "selected_self_dependency_timeline_ids" =>
        selected_activity["self_dependency_timeline_ids"],
      "selected_duplicate_dependency_activity_ids" =>
        selected_activity["duplicate_dependency_activity_ids"],
      "selected_duplicate_dependency_timeline_ids" =>
        selected_activity["duplicate_dependency_timeline_ids"],
      "selected_duplicate_exclusivity_activity_ids" =>
        selected_activity["duplicate_exclusivity_activity_ids"],
      "selected_duplicate_exclusivity_timeline_ids" =>
        selected_activity["duplicate_exclusivity_timeline_ids"],
      "selected_dependency_cycle_activity_ids" =>
        selected_activity["dependency_cycle_activity_ids"],
      "selected_dependency_cycle_timeline_ids" =>
        selected_activity["dependency_cycle_timeline_ids"],
      "selected_dependency_order_violation_activity_ids" =>
        selected_activity["dependency_order_violation_activity_ids"],
      "selected_dependency_order_violation_timeline_ids" =>
        selected_activity["dependency_order_violation_timeline_ids"],
      "selected_exclusivity_violation_activity_ids" =>
        selected_activity["exclusivity_violation_activity_ids"],
      "selected_exclusivity_violation_timeline_ids" =>
        selected_activity["exclusivity_violation_timeline_ids"],
      "selected_exclusivity_violation_group" => selected_activity["exclusivity_violation_group"]
    }
  end

  defp reason([]), do: "selected_timeline_integrity_issue_requires_review"

  defp reason(issue_types) do
    "selected_timeline_integrity_issue_requires_review:#{Enum.join(issue_types, ",")}"
  end

  defp put_selected_integrity_review_action(%{"required_operator_action" => action} = application)
       when action in ["none", "record_timeline_change", nil] do
    Map.put(application, "required_operator_action", "review_timeline_integrity")
  end

  defp put_selected_integrity_review_action(application), do: application

  defp put_selected_integrity_application_status(%{"application_status" => status} = application)
       when status in ["source_unchanged", "replacement_unchanged", "replacement_recorded"] do
    Map.put(application, "application_status", "selected_timeline_integrity_review_required")
  end

  defp put_selected_integrity_application_status(application), do: application

  def gate(
        %{"transition_decision" => decision} = transition_decision,
        source_activity,
        replacement_activity,
        opts
      ) do
    source =
      Orbital.Timeline.Transitions.TransitionApplication.transition_application_activity(
        source_activity,
        opts
      )

    replacement =
      Orbital.Timeline.Transitions.TransitionApplication.transition_application_activity(
        replacement_activity,
        opts
      )

    decision
    |> Orbital.Timeline.Transitions.TransitionApplication.selection(source, replacement)
    |> Map.get("selected_activity")
    |> case do
      %{} = selected_activity ->
        selected_activity
        |> List.wrap()
        |> Orbital.Timeline.Transitions.TransitionApplication.annotate_transition_selected_activities(
          opts
        )
        |> case do
          [%{} = selected_with_integrity] ->
            gate_decision(
              transition_decision,
              selected_with_integrity
            )

          _other ->
            transition_decision
        end

      _other ->
        transition_decision
    end
  end

  def gate(
        transition_decision,
        _source_activity,
        _replacement_activity,
        _opts
      ),
      do: transition_decision

  defp gate_decision(
         transition_decision,
         selected_activity
       ) do
    if Orbital.Activity.Timeline.Rows.integrity_review?(selected_activity) do
      issue_types =
        Orbital.Activity.Timeline.Normalize.list_value(
          selected_activity,
          "timeline_integrity_issue_types"
        )

      reason = reason(issue_types)

      transition_decision
      |> Map.put("transition_decision", "review")
      |> Map.put("transition_decision_reason", reason)
      |> Map.put("requires_operator_review", true)
      |> Map.put("required_operator_action", "review_timeline_integrity")
      |> Map.merge(context(selected_activity))
      |> Map.update("reason", reason, fn current_reason ->
        if current_reason in [nil, "no_timeline_change"], do: reason, else: current_reason
      end)
      |> Orbital.Artifact.Encoding.compact_map()
    else
      transition_decision
    end
  end

  def validate(
        activity,
        opts
      ) do
    if Keyword.get(opts, :validate_selected_integrity?, false) do
      activity
      |> List.wrap()
      |> Orbital.Timeline.Transitions.TransitionApplication.annotate_transition_selected_activities(
        opts
      )
      |> case do
        [%{} = selected_with_integrity] ->
          if Orbital.Activity.Timeline.Rows.integrity_review?(selected_with_integrity) do
            {:error, selected_integrity_error(selected_with_integrity)}
          else
            {:ok, selected_with_integrity}
          end

        _other ->
          {:ok, activity}
      end
    else
      {:ok, activity}
    end
  end

  def raise_status_error!(%{"field" => "timeline_integrity"} = transition) do
    raise ArgumentError,
          "unsafe timeline activity selected integrity: #{transition["operator_action_reason"]}"
  end

  def raise_status_error!(transition) do
    raise ArgumentError,
          "unsafe timeline activity status transition #{transition["from"]} -> #{transition["to"]}: #{transition["operator_action_reason"]}"
  end

  def raise_approval_status_error!(%{"field" => "timeline_integrity"} = transition) do
    raise ArgumentError,
          "unsafe timeline activity selected integrity: #{transition["operator_action_reason"]}"
  end

  def raise_approval_status_error!(transition) do
    raise ArgumentError,
          "unsafe timeline activity approval transition #{transition["from"]} -> #{transition["to"]}: #{transition["operator_action_reason"]}"
  end

  def raise_lifecycle_event_error!(%{"field" => "timeline_integrity"} = transition) do
    raise ArgumentError,
          "unsafe timeline activity selected integrity: #{transition["operator_action_reason"]}"
  end

  def raise_lifecycle_event_error!(transition) do
    raise ArgumentError,
          "unsafe timeline activity lifecycle event #{transition["field"]} transition #{transition["from"]} -> #{transition["to"]}: #{transition["operator_action_reason"]}"
  end

  defp selected_integrity_error(selected_activity) do
    %{
      "field" => "timeline_integrity",
      "transition_category" => "selected_timeline_integrity_review_required",
      "requires_operator_review" => true,
      "required_operator_action" => "review_timeline_integrity",
      "operator_action_reason" =>
        reason(
          Orbital.Activity.Timeline.Normalize.list_value(
            selected_activity,
            "timeline_integrity_issue_types"
          )
        )
    }
    |> Map.merge(context(selected_activity))
    |> Orbital.Artifact.Encoding.compact_map()
  end
end
