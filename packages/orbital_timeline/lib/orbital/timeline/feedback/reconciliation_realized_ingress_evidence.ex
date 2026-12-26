defmodule Orbital.Timeline.Feedback.ReconciliationRealizedIngressEvidence do
  @moduledoc false
  require Orbital.Activity.Timeline.Sparse, as: Sparse

  def append(pairs, realized) do
    Sparse.pairs(
      %{
        "realized_timeline_id" => value(realized, "timeline_id"),
        "realized_activity_id" => value(realized, "realized_activity_id"),
        "realized_source" => value(realized, "source"),
        "realized_provider" => value(realized, "provider"),
        "realized_source_quality" => value(realized, "source_quality"),
        "realized_adapter" => value(realized, "adapter"),
        "realized_adapter_version" => value(realized, "adapter_version"),
        "realized_external_id" => value(realized, "external_id"),
        "realized_schema_contract" => value(realized, "schema_contract"),
        "realized_trust_boundary" => value(realized, "trust_boundary"),
        "realized_received_at" => value(realized, "received_at"),
        "realized_ingested_at" => value(realized, "ingested_at"),
        "realized_provenance" => value(realized, "provenance"),
        "invalid_realized_feedback_input" => value(realized, "invalid_realized_feedback_input"),
        "invalid_realized_feedback_input_reason" =>
          value(realized, "invalid_realized_feedback_input_reason"),
        "invalid_realized_feedback_sections" =>
          value(realized, "invalid_realized_feedback_sections"),
        "unsupported_realized_status" => value(realized, "unsupported_realized_status"),
        "invalid_scheduler_handoff" => value(realized, "invalid_scheduler_handoff"),
        "invalid_scheduler_handoff_reason" => value(realized, "invalid_scheduler_handoff_reason"),
        "source_scheduler_handoff" => value(realized, "source_scheduler_handoff")
      },
      pairs
    )
  end

  defp value(map, key) do
    case map do
      %{^key => value} -> value
      _ -> nil
    end
  end
end
