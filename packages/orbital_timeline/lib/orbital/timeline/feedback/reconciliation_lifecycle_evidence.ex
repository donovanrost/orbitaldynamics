defmodule Orbital.Timeline.Feedback.ReconciliationLifecycleEvidence do
  @moduledoc false
  require Orbital.Activity.Timeline.Sparse, as: Sparse

  alias Orbital.Timeline
  alias Orbital.Timeline.Feedback.ArtifactValue

  def append(pairs, planned, realized) do
    protection_decision = feedback_protection_decision(planned, realized)

    Sparse.pairs(
      %{
        "status" => row_status(planned, realized),
        "planned_type" => value(planned, "type"),
        "realized_type" => value(realized, "type"),
        "planned_status" => value(planned, "status"),
        "realized_status" => value(realized, "status"),
        "feedback_status" => value(realized, "feedback_status"),
        "status_transition" => feedback_status_transition(planned, realized),
        "planned_protection_decision" => value(protection_decision, "protection_decision"),
        "planned_protection_category" => value(protection_decision, "protection_category"),
        "planned_protection_reason" => value(protection_decision, "reason"),
        "source_protection_decision" => protection_decision,
        "planned_activity" => value(planned, "source_activity"),
        "realized_activity" => value(realized, "source_activity"),
        "source_activity_context" => feedback_source_activity_context(planned),
        "realized_activity_context" => value(realized, "realized_activity_context")
      },
      pairs
    )
  end

  defp row_status(nil, %{}), do: "realized_only"
  defp row_status(%{}, nil), do: "planned_only"
  defp row_status(%{}, %{}), do: "matched"

  defp feedback_status_transition(nil, nil), do: nil

  defp feedback_status_transition(planned, realized)
       when is_map_key(planned, "invalid_activity_input") or
              is_map_key(planned, :source_lifecycle) do
    Timeline.status_transition(
      planned["source_activity"],
      if(realized, do: Map.put(realized["source_activity"], "status", realized["status"]))
    )
  end

  defp feedback_status_transition(
         planned,
         %{"source_activity" => %{"direction" => direction}} = realized
       )
       when not is_binary(direction) and not is_nil(direction) do
    Timeline.status_transition(
      value(planned, "source_activity"),
      Map.put(realized["source_activity"], "status", realized["status"])
    )
  end

  defp feedback_status_transition(planned, realized) do
    Orbital.Activity.Timeline.Lifecycle.TransitionPolicy.build(
      "status",
      value(planned, "normalized_status"),
      value(realized, "status")
    )
  end

  defp feedback_protection_decision(nil, _realized), do: nil
  defp feedback_protection_decision(%{"invalid_activity_input" => true}, _realized), do: nil

  defp feedback_protection_decision(%{"source_activity" => source} = planned, realized)
       when is_map_key(planned, :source_lifecycle) or not is_map_key(planned, "timeline_id") or
              :erlang.map_get("invalid_activity_input", source) == true do
    opts = if realized, do: [realized_status: realized["status"]], else: []
    Timeline.protection_decision(source, opts)
  end

  defp feedback_protection_decision(planned, realized) do
    Orbital.Activity.Timeline.Normalize.projected_protection_decision(
      planned,
      value(realized, "status")
    )
  end

  defp feedback_source_activity_context(nil), do: nil

  defp feedback_source_activity_context(%{"invalid_activity_input" => true} = planned) do
    (value(planned, "source_activity_context") || %{})
    |> Map.merge(%{
      "command_authority_status" => value(planned, "command_authority_status"),
      "required_authority" => value(planned, "required_authority"),
      "command_safety_status" => value(planned, "command_safety_status"),
      "command_authorized" => value(planned, "command_authorized"),
      "command_safety_checked" => value(planned, "command_safety_checked")
    })
    |> ArtifactValue.compact_map()
  end

  defp feedback_source_activity_context(planned), do: planned["source_activity_context"]

  defp value(map, key) do
    case map do
      %{^key => value} -> value
      _ -> nil
    end
  end
end
