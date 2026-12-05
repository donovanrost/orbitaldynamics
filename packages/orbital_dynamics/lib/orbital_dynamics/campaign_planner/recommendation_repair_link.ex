defmodule OrbitalDynamics.CampaignPlanner.RecommendationRepairLink do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.PlanBranch

  def rows(%PlanBranch{} = recommended) do
    link_capacity_report =
      recommended.repair_result
      |> Map.get("link_capacity_report", %{})
      |> Encoding.stringify_keys()

    shortfall = Map.get(link_capacity_report, "selected_downlink_shortfall_mb")

    if positive_number?(shortfall) do
      required = Map.get(link_capacity_report, "required_downlink_mb")
      selected = Map.get(link_capacity_report, "selected_capacity_adjusted_throughput_mb")

      [
        %{
          "type" => "repair_link_capacity",
          "recommended_branch_id" => recommended.id,
          "required_downlink_mb" => required,
          "selected_capacity_adjusted_throughput_mb" => selected,
          "selected_downlink_shortfall_mb" => shortfall,
          "downlink_requirement_status" =>
            Map.get(link_capacity_report, "downlink_requirement_status"),
          "selected_contact_count" => Map.get(link_capacity_report, "selected_contact_count"),
          "selected_contact_ids" => Map.get(link_capacity_report, "selected_contact_ids"),
          "reason" =>
            "selected repaired downlink capacity #{selected} MB below required #{required} MB by #{shortfall} MB"
        }
        |> Encoding.compact_map()
      ]
    else
      []
    end
  end

  def rows(_branch), do: []

  defp positive_number?(value), do: is_number(value) and value > 0.0
end
