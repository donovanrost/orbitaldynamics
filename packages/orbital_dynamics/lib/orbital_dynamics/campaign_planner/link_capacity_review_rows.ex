defmodule OrbitalDynamics.CampaignPlanner.LinkCapacityReviewRows do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Branches, as: LinkCapacityBranches

  def source(%{"source_link_capacity" => %{} = source}) when map_size(source) > 0,
    do: {source, "source_link_capacity"}

  def source(row), do: {row, "link_capacity_review"}

  def review_row?(row) do
    (row["source_review_type"] == "link_capacity_review" or
       row["review_type"] == "link_capacity_review" or
       row["import_action"] == "review_link_capacity") and
      LinkCapacityBranches.pressure_row?(row)
  end
end
