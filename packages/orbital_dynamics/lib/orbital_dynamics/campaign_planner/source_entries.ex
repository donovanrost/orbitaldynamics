defmodule OrbitalDynamics.CampaignPlanner.SourceEntries do
  @moduledoc """
  The planner's `{report, source_path}` view of the collect registry.

  The registry (`OrbitalDynamics.CampaignEvidence.Families.Collect`) returns `{path, report}`
  entries; the planner's pressure rows and operational feedback sources still take
  `{report, source_path}`. This module is the one place that swaps the order, so the
  source-report modules of the planner stay a thin layer over the registry. It goes when those
  consumers take `{path, report}`.
  """

  alias Orbital.Lineage.Collect, as: Engine
  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The reports of `family` in a mission state: directly, then in wrapping artifacts."
  def mission_state(family, mission_state),
    do: family |> Collect.mission_state_reports(mission_state) |> flip()

  @doc "The reports of `family` in a prior plan."
  def prior_plan(family, prior_plan),
    do: family |> Collect.prior_plan_reports(prior_plan) |> flip()

  @doc "The reports stored directly under the keys of `family` in a prior plan."
  def prior_plan_direct(family, prior_plan),
    do: family |> Collect.prior_plan_direct_reports(prior_plan) |> flip()

  @doc "The summaries of `family` stored under one summary key of a mission state."
  def summaries(family, mission_state, key),
    do: family |> Collect.summaries(mission_state, key) |> flip()

  @doc "The reports under `keys` directly in a container."
  def direct(container, prefix, keys),
    do: Engine.planner_entries(Collect.profile(), container, prefix, direct: keys) |> flip()

  @doc "The reports under `keys` in the container's wrapping artifacts."
  def embedded(container, prefix, keys),
    do: Engine.planner_entries(Collect.profile(), container, prefix, embedded: keys) |> flip()

  @doc "The container's wrapping artifacts as `{artifact, path}`."
  def result_artifacts(container, prefix) do
    Collect.profile()
    |> Engine.planner_artifacts(Orbital.Artifact.Encoding.encode_value(container), prefix)
    |> flip()
  end

  @doc "The report with the artifact's trust boundary at its top level (unless it has one)."
  def inherit(report, artifact) do
    trust_boundary =
      Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"]) ||
        Map.get(artifact, "trust_boundary") || get_in(artifact, ["provenance", "trust_boundary"]) ||
        get_in(artifact, ["metadata", "trust_boundary"])

    if trust_boundary in [nil, ""],
      do: report,
      else: Map.put_new(report, "trust_boundary", trust_boundary)
  end

  @doc "The entries `entries_fun.(artifact, path)` finds in each `{artifact, path}`, each inheriting the artifact's trust boundary."
  def inherited_entries(artifacts, entries_fun) do
    Enum.flat_map(artifacts, fn {artifact, path} ->
      artifact = Orbital.Artifact.Encoding.stringify_keys(artifact || %{})

      artifact
      |> entries_fun.(path)
      |> Enum.map(fn {entry, entry_path} -> {inherit(entry, artifact), entry_path} end)
    end)
  end

  @doc "The reports of the entries: `nil`, the one report or the list."
  def report_or_reports(entries) do
    case Enum.map(entries, fn {report, _path} -> report end) do
      [] -> nil
      [report] -> report
      reports -> reports
    end
  end

  defp flip(entries), do: Enum.map(entries, fn {first, second} -> {second, first} end)
end
