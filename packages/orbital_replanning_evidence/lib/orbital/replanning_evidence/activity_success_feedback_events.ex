defmodule Orbital.ReplanningEvidence.ActivitySuccessFeedbackEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport,
    only: [low_feedback_factor?: 2, operational_feedback_event: 4]

  alias Orbital.ReplanningEvidence.OperationalFeedbackPlanningContext, as: PlanningContext

  # kind => event type, factor field and operational-feedback field, feedback keys and scope of an
  # activity
  @kinds %{
    command: %{
      type: "command_success_feedback",
      factor: "command_success_factor",
      field: "command_success_rate",
      keys: &PlanningContext.command_feedback_keys/1,
      scope: &PlanningContext.command_feedback_scope/2
    },
    maneuver: %{
      type: "maneuver_success_feedback",
      factor: "maneuver_success_factor",
      field: "maneuver_success_rate",
      keys: &PlanningContext.maneuver_feedback_keys/1,
      scope: &PlanningContext.maneuver_feedback_scope/2
    }
  }

  def maneuver(factors, maneuver_activities, threshold, horizon_end_s, trust_boundary)
      when is_map(factors),
      do:
        events(
          :maneuver,
          factors,
          maneuver_activities,
          threshold,
          {horizon_end_s, trust_boundary}
        )

  def command(factors, command_activities, threshold, horizon_end_s, trust_boundary)
      when is_map(factors),
      do:
        events(:command, factors, command_activities, threshold, {horizon_end_s, trust_boundary})

  defp events(kind, factors, activities, threshold, window) do
    spec = Map.fetch!(@kinds, kind)

    factors
    |> Enum.flat_map(fn
      {"default", factor} ->
        if low_feedback_factor?(factor, threshold) do
          Enum.map(activities, &event(spec, &1, factor, "default", "default", window))
        else
          []
        end

      {feedback_key, factor} ->
        if low_feedback_factor?(factor, threshold) do
          activities
          |> Enum.filter(&(feedback_key in spec.keys.(&1)))
          |> Enum.map(
            &event(spec, &1, factor, spec.scope.(&1, feedback_key), feedback_key, window)
          )
        else
          []
        end
    end)
    |> Enum.sort_by(&{&1["activity_id"], &1["feedback_key"], &1[spec.factor]})
  end

  defp event(spec, activity, factor, scope, feedback_key, {horizon_end_s, trust_boundary}) do
    operational_feedback_event(
      spec.type,
      spec.field,
      %{
        "activity_id" => Map.get(activity, "id") || Map.get(activity, "activity_id"),
        "scenario_id" => Map.get(activity, "scenario_id"),
        spec.factor => factor |> max(0.0) |> min(1.0),
        "feedback_key" => feedback_key
      },
      %{
        scope: scope,
        key: feedback_key,
        horizon_end_s: horizon_end_s,
        trust_boundary: trust_boundary
      }
    )
  end
end
