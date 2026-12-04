defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactIntent do
  @moduledoc false

  # contact_intent.v1 intents and contact_intent_summary.v1 summaries: direct and
  # result artifact sources, and the contact intent review rows of review
  # packages and import manifests (one source per row, inheriting the package's
  # trust boundary).

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @fields [
    "source_contact_intent",
    "source_contact_intents",
    "source_contact_intent_summary",
    "contact_intent_summary",
    "contact_intent",
    "contact_intents"
  ]

  @review_types {"contact_intent_review", "review_contact_intent"}

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@fields),
      result_artifact: @fields,
      review: &review_intents/3,
      entries: :lists,
      report?: &source?/1
    )
  end

  defp source?(%{} = source), do: intent?(source) or summary?(source)
  defp source?(_source), do: false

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

  # Intents are review rows rebuilt from key-stringified rows.
  defp review_intents(kind, path, container) do
    package = Collection.encode(container, :lists)

    package
    |> Collection.review_rows(kind, @review_types, &intent/1)
    |> Enum.map(&Collection.inherit_trust_boundary(&1, package))
    |> Enum.with_index()
    |> Enum.map(fn {intent, index} ->
      {"#{path}.rows.source_contact_intent[#{index}]", intent}
    end)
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
end
