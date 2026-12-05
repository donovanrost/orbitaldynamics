defmodule OrbitalDynamics.CadenceImport.CampaignRowBuilder do
  @moduledoc false

  alias OrbitalDynamics.CadenceImport.{JsonNormalization, ManifestMapNormalization}

  def operational_feedback_context(provenance) do
    OrbitalDynamics.CadenceImport.OperationalFeedbackManifestContext.build(
      provenance,
      stringify_keys: &stringify_keys/1,
      encode_json_value: &encode_json_value/1,
      compact_map: &compact_map/1
    )
  end

  defp stringify_keys(value), do: JsonNormalization.stringify_keys(value)

  defp encode_json_value(value), do: JsonNormalization.encode_json_value(value)

  defp compact_map(map), do: ManifestMapNormalization.compact(map)
end
