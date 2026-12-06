defmodule OrbitalDynamics.HandoffManifest.ImportReadinessPolicy do
  @moduledoc false

  def scheduler_handoff_present?(%{"has_scheduler_handoff" => value}, _status)
      when is_boolean(value),
      do: value

  def scheduler_handoff_present?(_row, "missing"), do: false

  def scheduler_handoff_present?(row, _status) do
    present_string?(row["scheduler_handoff_id"]) ||
      present_string?(row["scheduler_handoff_type"]) ||
      is_map(row["scheduler_handoff"])
  end

  def adapter_import_status("invalid", _approval_status), do: "review_required_before_import"
  def adapter_import_status("missing", _approval_status), do: "blocked_missing_scheduler_handoff"
  def adapter_import_status("not_applicable", _approval_status), do: "not_applicable"

  def adapter_import_status(_status, approval_status)
      when approval_status in ["operator_review_required", "blocked_by_policy"] do
    "review_required_before_import"
  end

  def adapter_import_status("present", _approval_status), do: "ready_for_import"
  def adapter_import_status(_status, _approval_status), do: "review_required_before_import"

  defp present_string?(value), do: is_binary(value) and value != ""
end
