defmodule OrbitalDynamics.Timeline.DiffProtectionContextPolicy do
  @moduledoc false

  def build(_prefix, nil), do: %{}
  def build(_prefix, row) when row == %{}, do: %{}

  def build(prefix, row) do
    decision =
      row
      |> Map.put("id", row["activity_id"])
      |> OrbitalDynamics.Timeline.Preservation.protection_decision()

    %{
      "#{prefix}_protection_decision" => decision,
      "#{prefix}_protection_category" => decision["protection_category"],
      "#{prefix}_protection_reason" => decision["reason"]
    }
  end
end
