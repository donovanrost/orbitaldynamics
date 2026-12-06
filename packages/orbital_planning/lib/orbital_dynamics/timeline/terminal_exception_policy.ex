defmodule OrbitalDynamics.Timeline.TerminalExceptionPolicy do
  @moduledoc false

  def terminal?(row, terminal_exception_statuses) do
    row["status"] in terminal_exception_statuses or
      row["operator_action_reason"] in [
        "contact_success_false_requires_review",
        "command_success_false_requires_review"
      ] or
      OrbitalDynamics.Timeline.Report.provider_result_failure?(Map.get(row, "contact_result")) or
      OrbitalDynamics.Timeline.Report.provider_result_failure?(Map.get(row, "command_result"))
  end
end
