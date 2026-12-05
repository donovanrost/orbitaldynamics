defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffStatusTransitionFields do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{RepairRealizedState, ValueEncoding}

  @realized_statuses ~w(completed executed partial missed failed canceled cancelled rejected delayed)

  def realized_status(row) do
    [
      row["replacement_realized_status"],
      get_in(row, ["replacement_activity_context", "realized_status"]),
      row["realized_status"],
      row["replacement_status"],
      get_in(row, ["replacement_activity_context", "status"]),
      get_in(row, ["status_transition", "to"]),
      row["status"]
    ]
    |> Enum.map(&RepairRealizedState.normalize_status_value(&1))
    |> Enum.find(&(&1 in @realized_statuses))
  end

  def status_transition(row) do
    case row["status_transition"] do
      %{} = transition -> Encoding.stringify_keys(transition)
      _transition -> nil
    end
  end

  def transition_field(row, field) do
    row[field] || get_in(row, ["status_transition", field])
  end

  def transition_reason(row) do
    transition_field(row, "transition_reason") ||
      transition_field(row, "reason")
  end
end
