defmodule OrbitalDynamics.CampaignPlanner.ResourceProjectionSourceReports do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  # Resource projection reports, flow summaries and the result artifact
  # wrappers that carry candidate refresh source reports.

  alias OrbitalDynamics.CampaignPlanner.StrategyCandidateSource
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  @artifact_keys ["source_result_artifact", "result_artifact"]

  def reports(mission_state), do: SourceEntries.mission_state(:resource_projection, mission_state)

  def prior_plan_reports(prior_plan),
    do: SourceEntries.prior_plan(:resource_projection, prior_plan)

  @doc """
  The mission state's `artifact_key` artifacts (maps or lists of maps) cut
  to their wrapper and candidate refresh source report fields, when they
  carry a source report: `nil`, one artifact or the list.
  """
  def flow_summary_result_artifacts(mission_state, artifact_key)
      when artifact_key in @artifact_keys do
    (mission_state || %{})
    |> Encoding.stringify_keys()
    |> Map.get(artifact_key)
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.flat_map(fn artifact ->
      artifact =
        artifact
        |> Encoding.stringify_keys()
        |> Map.take(wrapper_payload_keys())
        |> Encoding.compact_map()

      if Enum.any?(source_report_payload_keys(), &Map.has_key?(artifact, &1)) do
        [
          artifact
          |> Map.put_new("schema_contract", "result_artifact.v1")
          |> Map.put_new("artifact_type", "mission_state_result_artifact")
        ]
      else
        []
      end
    end)
    |> case do
      [] -> nil
      [artifact] -> artifact
      artifacts -> artifacts
    end
  end

  @doc "The result artifact inputs of a candidate refresh built from a mission state."
  def candidate_refresh_source_inputs(mission_state),
    do: Map.new(@artifact_keys, &{&1, flow_summary_result_artifacts(mission_state, &1)})

  defp wrapper_payload_keys do
    Enum.uniq(
      ["schema_contract", "artifact_type", "metadata", "provenance", "trust_boundary"] ++
        source_report_payload_keys()
    )
  end

  defp source_report_payload_keys do
    StrategyCandidateSource.source_report_input_fields()
    |> Enum.flat_map(fn {source_key, canonical_key} -> [source_key, canonical_key] end)
    |> Enum.uniq()
  end
end
