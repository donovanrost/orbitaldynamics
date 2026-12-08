defmodule Orbital.ReplanningEvidence.TargetPriorityFeedbackEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport, only: [operational_feedback_event: 4]

  def events(priorities, target_ids, threshold, horizon_end_s, trust_boundary)
      when is_map(priorities) do
    ctx = %{horizon_end_s: horizon_end_s, trust_boundary: trust_boundary}

    priorities
    |> Enum.flat_map(fn
      {"default", priority} ->
        if high_priority?(priority, threshold),
          do: Enum.map(target_ids, &event(&1, priority, "default", ctx)),
          else: []

      {target_id, priority} ->
        if target_id in target_ids and high_priority?(priority, threshold),
          do: [event(target_id, priority, "target", ctx)],
          else: []
    end)
    |> Enum.sort_by(&{&1["target_id"], -&1["priority"]})
  end

  def high_priority?(priority, threshold)
      when is_number(priority) and is_number(threshold),
      do: priority >= threshold

  def high_priority?(_priority, _threshold), do: false

  defp event(target_id, priority, scope, ctx) do
    operational_feedback_event(
      "target_priority_feedback",
      "target_priority_overrides",
      %{
        "target_id" => target_id,
        "priority" => priority,
        "required_observations" => 1,
        "allow_placeholder" => false
      },
      Map.merge(ctx, %{scope: scope, key: target_id})
    )
  end
end
