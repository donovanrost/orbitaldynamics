defmodule OrbitalDynamics.CampaignPlanner.ContactIntentSourceReports do
  @moduledoc false

  # Standalone contact_intent.v1 rows and contact intent summaries. Rows are
  # found directly and in result artifacts (inheriting their trust
  # boundary), lists expanded without index paths. Mission state result
  # artifacts are read from the mission state as given.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection
  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  @row_keys [
    "source_contact_intent",
    "contact_intent",
    "source_contact_intents",
    "contact_intents"
  ]
  @summary_keys ["source_contact_intent_summary", "contact_intent_summary"]

  def prior_plan_rows_with_source(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)
    rows(prior_plan, "prior_plan", @row_keys) ++ result_artifact_rows(prior_plan, "prior_plan")
  end

  def mission_state_rows_with_source(mission_state) do
    rows(mission_state, "mission_state", @row_keys) ++
      result_artifact_rows(mission_state, "mission_state")
  end

  def mission_state_source_contact_intent_rows_with_source(mission_state),
    do: rows(mission_state, "mission_state", ["source_contact_intent"])

  def mission_state_source_contact_intents_rows_with_source(mission_state),
    do: rows(mission_state, "mission_state", ["source_contact_intents"])

  def mission_state_canonical_contact_intent_rows_with_source(mission_state),
    do: rows(mission_state, "mission_state", ["contact_intent"])

  def mission_state_canonical_contact_intents_rows_with_source(mission_state),
    do: rows(mission_state, "mission_state", ["contact_intents"])

  def mission_state_source_contact_intent_summaries(mission_state),
    do: summaries(mission_state, "mission_state", ["source_contact_intent_summary"])

  def mission_state_canonical_contact_intent_summaries(mission_state),
    do: summaries(mission_state, "mission_state", ["contact_intent_summary"])

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(mission_state, [
      {"source_contact_intent", &mission_state_source_contact_intent_rows_with_source/1},
      {"source_contact_intents", &mission_state_source_contact_intents_rows_with_source/1},
      {"contact_intent", &mission_state_canonical_contact_intent_rows_with_source/1},
      {"contact_intents", &mission_state_canonical_contact_intents_rows_with_source/1},
      {"source_contact_intent_summary", &mission_state_source_contact_intent_summaries/1},
      {"contact_intent_summary", &mission_state_canonical_contact_intent_summaries/1}
    ])
  end

  def prior_plan_summaries_with_source(prior_plan) do
    summaries(prior_plan, "prior_plan", @summary_keys) ++
      Collection.embedded(prior_plan, "prior_plan", @summary_keys)
  end

  def mission_state_summaries_with_source(mission_state) do
    mission_state_source_contact_intent_summaries(mission_state) ++
      mission_state_canonical_contact_intent_summaries(mission_state) ++
      Collection.embedded_by_key(mission_state, "mission_state", @summary_keys)
  end

  defp summaries(container, prefix, keys),
    do: Collection.direct(Collection.stringified(container), prefix, keys)

  defp result_artifact_rows(container, prefix) do
    container
    |> Collection.result_artifacts(prefix)
    |> Collection.inherited_entries(&ValueEncoding.stringify_keys/1, &rows(&1, &2, @row_keys))
  end

  # The contact_intent.v1 maps under each key, (nested) lists expanded at the
  # key's path.
  defp rows(container, prefix, keys) do
    container = Collection.stringified(container)

    Enum.flat_map(keys, fn key -> key_rows(Map.get(container, key), "#{prefix}.#{key}") end)
  end

  defp key_rows(%{} = row, path) do
    case ValueEncoding.stringify_keys(row) do
      %{"schema_contract" => "contact_intent.v1"} = row -> [{row, path}]
      _row -> []
    end
  end

  defp key_rows(rows, path) when is_list(rows), do: Enum.flat_map(rows, &key_rows(&1, path))
  defp key_rows(_rows, _path), do: []
end
