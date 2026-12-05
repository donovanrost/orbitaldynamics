defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffObservationLightingConditionSeverity do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  def factor(status) when is_binary(status) do
    case ScalarValues.normalized_status_token(status) do
      status when status in ["eclipsed", "full_eclipse", "umbra", "dark", "unlit"] ->
        0.0

      "mostly_eclipsed" ->
        0.25

      status when status in ["penumbra", "partial_eclipse", "partial", "mixed_lighting"] ->
        0.5

      _status ->
        nil
    end
  end

  def factor(_status), do: nil
end
