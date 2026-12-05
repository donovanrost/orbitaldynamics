defmodule OrbitalDynamics.CampaignPlanner.ConstraintReviewRows do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def source(%{"source_constraint_row" => %{} = source})
      when map_size(source) > 0,
      do: {source, "source_constraint_row"}

  def source(row), do: {flattened_row(row), "constraint_review"}

  def flattened_row(row) do
    row
    |> Encoding.stringify_keys()
    |> Map.put_new("status", row["constraint_status"])
  end

  def review_row?(row) do
    (row["source_review_type"] == "constraint_review" or
       row["review_type"] == "constraint_review" or row["import_action"] == "review_constraint") and
      row["metric"] not in [nil, ""]
  end
end
