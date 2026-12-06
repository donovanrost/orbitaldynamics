defmodule OrbitalDynamics.Timeline.TransitionDecisionIntegrityPolicy do
  @moduledoc false

  def gate(
        %{"transition_decision" => decision} = transition_decision,
        source_activity,
        replacement_activity,
        opts
      ) do
    source =
      OrbitalDynamics.Timeline.TransitionApplicationActivityPolicy.transition_application_activity(
        source_activity,
        opts
      )

    replacement =
      OrbitalDynamics.Timeline.TransitionApplicationActivityPolicy.transition_application_activity(
        replacement_activity,
        opts
      )

    decision
    |> OrbitalDynamics.Timeline.TransitionApplicationPolicy.selection(source, replacement)
    |> Map.get("selected_activity")
    |> case do
      %{} = selected_activity ->
        selected_activity
        |> List.wrap()
        |> OrbitalDynamics.Timeline.Transition.annotate_transition_selected_activities(opts)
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
    if OrbitalDynamics.Timeline.RowStateClassificationPolicy.integrity_review?(selected_activity) do
      issue_types =
        OrbitalDynamics.Activity.Normalize.list_value(
          selected_activity,
          "timeline_integrity_issue_types"
        )

      reason = OrbitalDynamics.Timeline.SelectedIntegrityPolicy.reason(issue_types)

      transition_decision
      |> Map.put("transition_decision", "review")
      |> Map.put("transition_decision_reason", reason)
      |> Map.put("requires_operator_review", true)
      |> Map.put("required_operator_action", "review_timeline_integrity")
      |> Map.merge(OrbitalDynamics.Timeline.SelectedIntegrityPolicy.context(selected_activity))
      |> Map.update("reason", reason, fn current_reason ->
        if current_reason in [nil, "no_timeline_change"], do: reason, else: current_reason
      end)
      |> Orbital.Artifact.Encoding.compact_map()
    else
      transition_decision
    end
  end
end
