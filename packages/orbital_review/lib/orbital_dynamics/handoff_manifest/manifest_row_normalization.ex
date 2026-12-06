defmodule OrbitalDynamics.HandoffManifest.ManifestRowNormalization do
  @moduledoc false

  alias OrbitalDynamics.HandoffManifest.{CandidateDiffFields, JsonNormalization}

  def normalize(%{} = row, accepted_statuses) do
    row = CandidateDiffFields.reconcile_semantic_change_reasons(row)

    case Map.fetch(row, "scheduler_handoff_status") do
      {:ok, status} ->
        normalize_status(row, status, accepted_statuses)

      :error ->
        row
    end
  end

  defp normalize_status(row, status, accepted_statuses) do
    normalized_status = JsonNormalization.encode_json_value(status)

    if normalized_status in accepted_statuses do
      Map.put(row, "scheduler_handoff_status", normalized_status)
    else
      row
      |> Map.put("scheduler_handoff_status", "invalid")
      |> Map.put("import_status", "review_required_before_import")
      |> Map.put("has_scheduler_handoff", false)
      |> Map.put("invalid_scheduler_handoff", true)
      |> Map.put_new("invalid_scheduler_handoff_reason", "unsupported_scheduler_handoff_status")
      |> Map.put(
        "unsupported_scheduler_handoff_status",
        JsonNormalization.encode_json_value(status)
      )
    end
  end
end
