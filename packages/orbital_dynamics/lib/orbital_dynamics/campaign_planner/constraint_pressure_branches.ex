defmodule OrbitalDynamics.CampaignPlanner.ConstraintPressureBranches do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ConstraintDownlinkShortfallPressureEvents
  alias OrbitalDynamics.CampaignPlanner.ConstraintResourceMarginPressureEvents
  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  def branch(row, source_path, index) do
    row = normalize(row)

    row
    |> pressure_events(source_path)
    |> Enum.map(fn event ->
      identity = row["constraint_id"] || event["resource_field"] || event["type"] || index

      %{
        "id" => "derived_constraint_pressure_#{Branch.fragment(identity)}",
        "label" => "Derived constraint pressure #{identity}",
        "events" => [event],
        "metadata" =>
          %{
            "derived_source" => source_path,
            "constraint_id" => row["constraint_id"],
            "constraint_status" => row["status"]
          }
          |> Encoding.compact_map()
      }
    end)
  end

  defp normalize(row) do
    row
    |> normalize_field("status")
    |> normalize_field("violation_severity")
    |> normalize_field("metric")
  end

  defp normalize_field(row, field) do
    case Map.get(row, field) do
      value when value in [nil, ""] -> row
      value -> Map.put(row, field, ScalarValues.normalized_status_token(value))
    end
  end

  defp pressure_events(row, source_path) do
    resource_margin_events = ConstraintResourceMarginPressureEvents.events(row, source_path)

    cond do
      row["status"] not in ["fail", "warning"] ->
        []

      resource_margin_events != [] ->
        resource_margin_events

      true ->
        ConstraintDownlinkShortfallPressureEvents.events(row, source_path)
    end
  end
end
