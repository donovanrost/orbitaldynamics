defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.Collect do
  @moduledoc """
  Timeline feedback reports. Each one is a single map: lists are not expanded.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Collect, as: Engine
  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_feedback_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact_as_is | keys],
        scope_copies: {:drop, ["mission_state"]},
        entries: &entries/2,
        report?: [{:list, ["rows"]}]
      },
      planner: %{keys: keys, order: :key_major, report_keys: []}
    }
  end

  defp entries(path, value) do
    Engine.map_entries(path, value, fn entry_path, entry_value ->
      report = Encoding.encode_value(entry_value)
      if is_list(report["rows"]), do: {entry_path, report}
    end)
  end
end
