defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffResourceAvailabilityEvidence do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.OperationalFeedbackNormalization
  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  def evidence(row) do
    [
      side_evidence(row, "source"),
      row,
      side_evidence(row, "replacement")
    ]
    |> Enum.reduce(%{}, fn evidence, merged ->
      evidence =
        evidence
        |> Encoding.stringify_keys()
        |> OperationalFeedbackNormalization.normalize_resource_availability_aliases()
        |> Encoding.compact_map()

      Map.merge(merged, evidence)
    end)
  end

  def spacecraft_id(row, evidence) do
    evidence["spacecraft_id"] ||
      row["spacecraft_id"] ||
      row["scenario_id"] ||
      get_in(row, ["replacement_activity_context", "spacecraft_id"]) ||
      get_in(row, ["replacement_activity_context", "scenario_id"]) ||
      get_in(row, ["source_activity_context", "spacecraft_id"]) ||
      get_in(row, ["source_activity_context", "scenario_id"])
  end

  defp side_evidence(row, side) do
    context = Encoding.stringify_keys(row["#{side}_activity_context"] || %{})

    context
    |> ValueEncoding.put_default_if_present(
      "spacecraft_id",
      row["#{side}_spacecraft_id"]
    )
    |> ValueEncoding.put_default_if_present(
      "spacecraft_available",
      row["#{side}_spacecraft_available"]
    )
    |> ValueEncoding.put_default_if_present(
      "spacecraft_available?",
      row["#{side}_spacecraft_available?"]
    )
    |> ValueEncoding.put_default_if_present(
      "spacecraft_availability",
      row["#{side}_spacecraft_availability"]
    )
    |> ValueEncoding.put_default_if_present(
      "payload_available",
      row["#{side}_payload_available"]
    )
    |> ValueEncoding.put_default_if_present(
      "payload_available?",
      row["#{side}_payload_available?"]
    )
    |> ValueEncoding.put_default_if_present(
      "payload_status",
      row["#{side}_payload_status"]
    )
    |> ValueEncoding.put_default_if_present(
      "antenna_available",
      row["#{side}_antenna_available"]
    )
    |> ValueEncoding.put_default_if_present(
      "antenna_available?",
      row["#{side}_antenna_available?"]
    )
    |> ValueEncoding.put_default_if_present(
      "antenna_status",
      row["#{side}_antenna_status"]
    )
    |> ValueEncoding.put_default_if_present("degraded", row["#{side}_degraded"])
    |> ValueEncoding.put_default_if_present("degraded?", row["#{side}_degraded?"])
    |> ValueEncoding.put_default_if_present("mode", row["#{side}_mode"])
    |> ValueEncoding.put_default_if_present(
      "incompatible_activity_types",
      row["#{side}_incompatible_activity_types"]
    )
    |> ValueEncoding.put_default_if_present(
      "suppressed_activity_types",
      row["#{side}_suppressed_activity_types"]
    )
  end
end
