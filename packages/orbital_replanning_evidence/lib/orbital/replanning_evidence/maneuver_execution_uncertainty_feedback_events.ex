defmodule Orbital.ReplanningEvidence.ManeuverExecutionUncertaintyFeedbackEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport, only: [operational_feedback_event: 4]

  alias Orbital.ReplanningEvidence.OperationalFeedbackPlanningContext

  def events(feedback, maneuver_activities, policy, horizon_end_s, trust_boundary)
      when is_map(feedback) do
    feedback
    |> Enum.flat_map(fn
      {"default", %{} = uncertainty} ->
        if relevant?(uncertainty, policy) do
          Enum.map(maneuver_activities, fn activity ->
            event(
              activity,
              uncertainty,
              "default",
              "default",
              policy,
              horizon_end_s,
              trust_boundary
            )
          end)
        else
          []
        end

      {feedback_key, %{} = uncertainty} ->
        if relevant?(uncertainty, policy) do
          maneuver_activities
          |> Enum.filter(&(feedback_key in maneuver_feedback_keys(&1)))
          |> Enum.map(fn activity ->
            event(
              activity,
              uncertainty,
              maneuver_feedback_scope(activity, feedback_key),
              feedback_key,
              policy,
              horizon_end_s,
              trust_boundary
            )
          end)
        else
          []
        end

      {_feedback_key, _uncertainty} ->
        []
    end)
    |> Enum.sort_by(&{&1["activity_id"], &1["feedback_key"]})
  end

  defp relevant?(%{} = uncertainty, policy) do
    uncertainty["execution_uncertainty_status"] == "missing" or
      over_threshold?(
        uncertainty["timing_3sigma_s"],
        policy["maneuver_execution_timing_3sigma_threshold_s"]
      ) or
      over_threshold?(
        uncertainty["delta_v_3sigma_magnitude_km_s"],
        policy["maneuver_execution_delta_v_3sigma_threshold_km_s"]
      )
  end

  defp over_threshold?(value, threshold)
       when is_number(value) and is_number(threshold),
       do: value > threshold

  defp over_threshold?(_value, _threshold), do: false

  defp event(
         activity,
         uncertainty,
         source_scope,
         feedback_key,
         policy,
         horizon_end_s,
         trust_boundary
       ) do
    operational_feedback_event(
      "maneuver_execution_uncertainty_feedback",
      "maneuver_execution_uncertainty",
      %{
        "activity_id" => Map.get(activity, "id") || Map.get(activity, "activity_id"),
        "scenario_id" => Map.get(activity, "scenario_id"),
        "execution_uncertainty_status" => uncertainty["execution_uncertainty_status"],
        "execution_uncertainty" => uncertainty["execution_uncertainty"],
        "timing_3sigma_s" => uncertainty["timing_3sigma_s"],
        "timing_3sigma_threshold_s" => policy["maneuver_execution_timing_3sigma_threshold_s"],
        "delta_v_3sigma_km_s" => uncertainty["delta_v_3sigma_km_s"],
        "delta_v_3sigma_magnitude_km_s" => uncertainty["delta_v_3sigma_magnitude_km_s"],
        "delta_v_3sigma_magnitude_threshold_km_s" =>
          policy["maneuver_execution_delta_v_3sigma_threshold_km_s"],
        "execution_uncertainty_source" => uncertainty["execution_uncertainty_source"],
        "feedback_key" => feedback_key
      },
      %{
        scope: source_scope,
        key: feedback_key,
        horizon_end_s: horizon_end_s,
        trust_boundary: trust_boundary
      }
    )
  end

  defp maneuver_feedback_keys(activity) do
    OperationalFeedbackPlanningContext.maneuver_feedback_keys(activity)
  end

  defp maneuver_feedback_scope(activity, feedback_key) do
    OperationalFeedbackPlanningContext.maneuver_feedback_scope(activity, feedback_key)
  end
end
