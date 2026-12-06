defmodule OrbitalDynamics.CampaignPlanner.DirectOperationalFeedback do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization

  def prior_plan_feedback(prior_plan) do
    prior_plan
    |> prior_plan_sources()
    |> feedback_from_sources()
  end

  def prior_plan_metadata(prior_plan) do
    prior_plan
    |> prior_plan_sources()
    |> metadata_from_sources()
  end

  def prior_plan_sources(prior_plan) do
    prior_plan = Encoding.stringify_keys(prior_plan || %{})

    direct_sources =
      case Map.fetch(prior_plan, "operational_feedback") do
        {:ok, feedback} -> [{"prior_plan.operational_feedback", feedback}]
        :error -> []
      end

    result_artifact_sources =
      prior_plan
      |> prior_plan_result_artifacts_with_source()
      |> Enum.flat_map(fn {source_path, artifact} ->
        case Map.fetch(artifact, "operational_feedback") do
          {:ok, feedback} -> [{"#{source_path}.operational_feedback", feedback}]
          :error -> []
        end
      end)

    direct_sources ++ result_artifact_sources
  end

  def mission_state_feedback(mission_state) do
    mission_state
    |> mission_state_sources()
    |> feedback_from_sources()
  end

  def mission_state_metadata(mission_state) do
    mission_state
    |> mission_state_sources()
    |> metadata_from_sources()
  end

  def mission_state_sources(mission_state) do
    mission_state = Encoding.stringify_keys(mission_state || %{})

    direct_sources =
      case Map.fetch(mission_state, "operational_feedback") do
        {:ok, feedback} when is_map(feedback) and map_size(feedback) > 0 ->
          [{"mission_state.operational_feedback", feedback}]

        {:ok, feedback} when not is_map(feedback) ->
          [{"mission_state.operational_feedback", feedback}]

        {:ok, _feedback} ->
          []

        :error ->
          []
      end

    result_artifact_sources =
      mission_state
      |> mission_state_result_artifacts_with_source()
      |> Enum.flat_map(fn {source_path, artifact} ->
        case Map.fetch(artifact, "operational_feedback") do
          {:ok, feedback} -> [{"#{source_path}.operational_feedback", feedback}]
          :error -> []
        end
      end)

    direct_sources ++ result_artifact_sources
  end

  defp feedback_from_sources(sources) do
    sources
    |> Enum.filter(fn {_source_path, feedback} -> is_map(feedback) end)
    |> Enum.map(fn {_source_path, feedback} -> feedback end)
    |> case do
      [] ->
        sources
        |> Enum.map(fn {_source_path, feedback} -> feedback end)
        |> Enum.find(%{}, &(not is_nil(&1)))

      feedback_maps ->
        Enum.reduce(feedback_maps, Normalization.normalize(%{}), fn feedback, merged ->
          Normalization.merge(merged, feedback)
        end)
    end
  end

  defp metadata_from_sources(sources) do
    source_paths =
      sources
      |> Enum.map(fn {source_path, _feedback} -> source_path end)
      |> Enum.uniq()

    feedback_maps =
      sources
      |> Enum.map(fn {_source_path, feedback} -> feedback end)
      |> Enum.filter(&is_map/1)

    trust_boundaries =
      feedback_maps
      |> Enum.flat_map(fn feedback ->
        summary = TrustBoundaries.source_summary(feedback)
        summary |> Map.get("trust_boundaries") |> List.wrap()
      end)
      |> Enum.uniq()
      |> Enum.sort()

    feedback_trust_boundaries =
      feedback_maps
      |> Enum.flat_map(fn feedback ->
        summary = TrustBoundaries.source_summary(feedback)

        [
          Map.get(summary, "feedback_trust_boundaries"),
          TrustBoundaries.inferred_boundaries(feedback)
        ]
      end)
      |> TrustBoundaries.merge_maps()
      |> case do
        boundaries when boundaries == %{} -> nil
        boundaries -> boundaries
      end

    %{
      "source_report_paths" => if(source_paths == [], do: nil, else: source_paths),
      "trust_boundary_status" => if(trust_boundaries == [], do: nil, else: "declared"),
      "trust_boundaries" => if(trust_boundaries == [], do: nil, else: trust_boundaries),
      "feedback_trust_boundaries" => feedback_trust_boundaries
    }
    |> Encoding.compact_map()
  end

  defp prior_plan_result_artifacts_with_source(prior_plan) do
    SourceEntries.result_artifacts(prior_plan, "prior_plan")
  end

  defp mission_state_result_artifacts_with_source(mission_state) do
    SourceEntries.result_artifacts(mission_state, "mission_state")
  end
end
