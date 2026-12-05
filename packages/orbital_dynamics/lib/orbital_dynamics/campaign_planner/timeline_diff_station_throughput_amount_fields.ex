defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffStationThroughputAmountFields do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ContactThroughputFields

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStationThroughputAmountLookupFields

  def actual_mb(row) do
    case TimelineDiffStationThroughputAmountLookupFields.explicit_actual_mb(row) do
      value when is_number(value) ->
        value

      _value ->
        row
        |> evidence()
        |> ContactThroughputFields.actual_data_rate_contact_throughput_mb()
    end
  end

  def expected_mb(row) do
    case TimelineDiffStationThroughputAmountLookupFields.explicit_expected_mb(row) do
      value when is_number(value) ->
        value

      _value ->
        row
        |> evidence()
        |> ContactThroughputFields.expected_contact_throughput_mb()
    end
  end

  defp evidence(row) do
    [
      row["source_activity_context"],
      row,
      row["replacement_activity_context"]
    ]
    |> Enum.reduce(%{}, fn evidence, merged ->
      Map.merge(merged, Encoding.stringify_keys(evidence || %{}))
    end)
  end
end
