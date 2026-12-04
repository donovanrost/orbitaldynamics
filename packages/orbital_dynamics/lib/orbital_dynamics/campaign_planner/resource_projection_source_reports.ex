defmodule OrbitalDynamics.CampaignPlanner.ResourceProjectionSourceReports do
  @moduledoc false

  # Resource projection reports, flow summaries and the result artifact
  # wrappers that carry candidate refresh source reports.

  alias OrbitalDynamics.CampaignPlanner.{StrategyCandidateSource, ValueEncoding}
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @keys ["source_resource_projection_report", "resource_projection_report"]
  @flow_summary_keys [
    "source_resource_projection_flow_summary",
    "resource_projection_flow_summary"
  ]
  @artifact_keys ["source_result_artifact", "result_artifact"]

  def reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Enum.flat_map(@keys, &Collection.inherited(mission_state, "mission_state", [&1]))
  end

  def source_reports(mission_state),
    do: direct(mission_state, "source_resource_projection_report")

  def canonical_reports(mission_state), do: direct(mission_state, "resource_projection_report")

  def flow_summaries(mission_state, key) when key in @flow_summary_keys,
    do: direct(mission_state, key)

  @doc """
  The mission state's `artifact_key` artifacts (maps or lists of maps) cut
  to their wrapper and candidate refresh source report fields, when they
  carry a source report: `nil`, one artifact or the list.
  """
  def flow_summary_result_artifacts(mission_state, artifact_key)
      when artifact_key in @artifact_keys do
    mission_state = Collection.stringified(mission_state)

    mission_state
    |> Map.get(artifact_key)
    |> Collection.artifact_entries("mission_state.#{artifact_key}")
    |> Enum.flat_map(fn {artifact, _path} ->
      artifact =
        artifact
        |> ValueEncoding.stringify_keys()
        |> Map.take(wrapper_payload_keys())
        |> ValueEncoding.compact_map()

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

  def candidate_refresh_source_inputs(mission_state) do
    mission_state
    |> Collection.candidate_refresh_inputs([
      {"source_resource_projection_report", &source_reports/1},
      {"resource_projection_report", &canonical_reports/1}
      | for(key <- @flow_summary_keys, do: {key, &flow_summaries(&1, key)})
    ])
    |> Map.merge(Map.new(@artifact_keys, &{&1, flow_summary_result_artifacts(mission_state, &1)}))
  end

  def prior_plan_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", @keys) ++
      Collection.embedded(prior_plan, "prior_plan", @keys)
  end

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])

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
