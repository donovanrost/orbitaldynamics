defmodule OrbitalDynamics.CampaignEvidence.Families.ContactIntent.Collect do
  @moduledoc """
  Contact intents (`contact_intent.v2`) and contact intent summaries
  (`contact_intent_summary.v2`). The review rows of a package or manifest are one intent each,
  inheriting the container's trust boundary.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Collect, as: Engine
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  @review %{
    type: "contact_intent_review",
    action: "review_contact_intent",
    embedded: ["source_contact_intent"],
    defaults: [
      {"schema_contract", [{:fun, &__MODULE__.intent_contract/1}]},
      {"id", ["activity_id", "subject_id", "id"]},
      {"activity_id", ["activity_id", "subject_id"]},
      {"activity_type", ["activity_type"]},
      {"direction", ["direction"]}
    ]
  }

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    row_keys = Collect.keys(["contact_intent"]) ++ Collect.keys(["contact_intents"])

    keys =
      ~w(source_contact_intent source_contact_intents source_contact_intent_summary
         contact_intent_summary contact_intent contact_intents)

    %{
      refresh: %{
        direct: keys,
        artifact_fields: keys,
        rules: [
          {:report, [&intent?/1, {:field_in, "schema_contract", ["contact_intent_summary.v2"]}]}
        ],
        review: &review_intents/4
      },
      planner: %{
        keys: row_keys,
        prior_lists: true,
        list_paths: :flat,
        keep: &(&1["schema_contract"] == "contact_intent.v2")
      }
    }
  end

  @doc false
  def intent_contract(_row), do: "contact_intent.v2"

  @doc "Whether a report is a contact intent: contract `contact_intent.v2` (or none), an id and a ground station."
  def intent?(%{} = intent) do
    id = intent["id"] || intent["activity_id"]

    intent["schema_contract"] in [nil, "contact_intent.v2"] and id not in [nil, ""] and
      intent["ground_station_id"] not in [nil, ""]
  end

  def intent?(_intent), do: false

  defp review_intents(_kind, matcher, path, container) do
    container = Encoding.encode_value(container)

    container
    |> Engine.review_rows(matcher, @review)
    |> Enum.map(&ResultArtifactTrustBoundary.inherit(&1, container))
    |> Enum.with_index()
    |> Enum.map(fn {intent, index} ->
      {"#{path}.rows.source_contact_intent[#{index}]", intent}
    end)
  end
end
