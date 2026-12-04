defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactIntent do
  @moduledoc false

  # contact_intent.v1 intents and contact_intent_summary.v1 summaries: direct and
  # result artifact sources, and the contact intent review rows of review
  # packages and import manifests (one source per row, inheriting the package's
  # trust boundary).

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks

  @fields [
    "source_contact_intent",
    "source_contact_intents",
    "source_contact_intent_summary",
    "contact_intent_summary",
    "contact_intent",
    "contact_intents"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: @fields,
      result_artifact: @fields,
      review: &review_intents/3,
      entries: &entries/2,
      build_entries: &build_entries/3,
      report?: &source?/1
    )
  end

  def entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      source = Collection.stringify_keys(entry_value)

      if source?(source) do
        {entry_path, source}
      end
    end)
  end

  def source?(%{} = source), do: intent?(source) or summary?(source)
  def source?(_source), do: false

  defp intent?(intent) do
    schema_contract = Map.get(intent, "schema_contract") || Map.get(intent, :schema_contract)
    id = Map.get(intent, "id") || Map.get(intent, :id) || Map.get(intent, "activity_id")
    station_id = Map.get(intent, "ground_station_id") || Map.get(intent, :ground_station_id)

    schema_contract in [nil, "contact_intent.v1"] and id not in [nil, ""] and
      station_id not in [nil, ""]
  end

  defp summary?(summary) do
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)
    schema_contract == "contact_intent_summary.v1"
  end

  defp build_entries(path, value, builder) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      source = Collection.stringify_keys(entry_value)

      builder.(entry_path, source)
      |> Enum.map(&inherit_trust_boundary(&1, source))
      |> Enum.with_index()
      |> Enum.map(fn {intent, index} ->
        {"#{entry_path}.rows.source_contact_intent[#{index}]", intent}
      end)
    end)
  end

  defp review_intents(artifact_key, _path, container) do
    Collection.review_rows(
      artifact_key,
      container,
      "contact_intent_review",
      "review_contact_intent",
      &intent/1
    )
  end

  defp intent(row) do
    Collection.review_row(row, ["source_contact_intent"], [
      {"schema_contract", "contact_intent.v1"},
      {"id", row["activity_id"] || row["subject_id"] || row["id"]},
      {"activity_id", row["activity_id"] || row["subject_id"]},
      {"activity_type", row["activity_type"]},
      {"direction", row["direction"]}
    ])
  end

  # Intents are review rows rebuilt from key-stringified rows, and the package
  # is key-stringified, so its trust boundary is already encoded.
  defp inherit_trust_boundary(intent, package) do
    trust_boundary = Collection.trust_boundary(package)

    if trust_boundary in [nil, ""] or
         OperationalFeedback.source_timeline_feedback_trust_boundaries(intent) != [] do
      intent
    else
      Map.update(intent, "provenance", %{"trust_boundary" => trust_boundary}, fn
        %{} = provenance -> Map.put_new(provenance, "trust_boundary", trust_boundary)
        _provenance -> %{"trust_boundary" => trust_boundary}
      end)
    end
  end
end
