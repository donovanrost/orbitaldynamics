defmodule Orbital.Components.Record.Document do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :title, Fields.text(), required: true
  field :publisher, Fields.text(), required: true
  field :revision, Fields.text(), required: true
  field :origin, enum(~w(vendor third_party internal synthetic_example)), required: true
  field :document_number, Fields.text()
  field :issued_on, Fields.date()
  field :url, Fields.text()
  field :sha256, Fields.sha()

  def semantic_checks(%{"issued_on" => date}, path),
    do: Fields.check_date(date, "#{path}.issued_on")

  def semantic_checks(_, _), do: []
end

defmodule Orbital.Components.Record do
  @moduledoc "A revision of an orderable part with attributed, individually addressable facts."
  use Orbital.Artifact.Spec,
    contract: "component_record.v1",
    family: "component_record",
    version: 1,
    closed: true,
    json_boundary: true

  alias Orbital.Components.{Fact, Fields}
  schema_contract_field()
  field :id, Fields.record_id(), required: true
  field :record_revision, Fields.text(), required: true
  field :kind, Fields.stem(), required: true

  field :part, :object, required: true, closed: true do
    field :manufacturer, Fields.text(), required: true
    field :part_number, Fields.text(), required: true
    field :name, Fields.text()
    field :family, Fields.text()
  end

  field :documents, map_of(nested(__MODULE__.Document), key_pattern: Fields.stem_pattern()),
    required: true

  field :facts, map_of(Fact.type(), key_pattern: Fields.stem_pattern()),
    required: true,
    schema: %{"minProperties" => 1}

  field :curation, :object, required: true, closed: true do
    field :transcribed_by, Fields.text(), required: true
    field :transcribed_on, Fields.date(), required: true
    field :reviewed_by, Fields.text()
    field :reviewed_on, Fields.date()
  end

  field :notes, Fields.text()

  @doc "SHA-256 of the canonical JSON record, including its provenance."
  def digest(record), do: Orbital.Artifact.Encoding.content_digest(record)

  def semantic_checks(record, path) do
    facts = record["facts"]

    dates =
      for key <- ~w(transcribed_on reviewed_on),
          Map.has_key?(record["curation"], key),
          issue <- Fields.check_date(record["curation"][key], "#{path}.curation.#{key}"),
          do: issue

    nulls(record, path) ++
      dates ++ references(facts, record["documents"], path) ++ derivations(facts, path)
  end

  # Optional fields are omitted. A JSON null cannot stand in for a measurement or a citation.
  defp nulls(map, path) when is_map(map),
    do: Enum.flat_map(map, fn {k, v} -> nulls(v, "#{path}.#{k}") end)

  defp nulls(v, path) when v in [nil, :null], do: [issue(path, "omit a missing field")]
  defp nulls(_, _), do: []

  defp references(facts, documents, path) do
    for {id, %{"source" => %{"document" => doc}}} <- facts,
        not Map.has_key?(documents, doc),
        do: issue("#{path}.facts.#{id}.source.document", "unknown document")
  end

  defp derivations(facts, path) when map_size(facts) == 0,
    do: [issue("#{path}.facts", "at least one fact is required")]

  defp derivations(facts, path) do
    Enum.reduce_while(Map.keys(facts), {:ok, MapSet.new()}, fn id, {:ok, done} ->
      case visit(id, facts, MapSet.new(), done) do
        {:ok, _} = ok -> {:cont, ok}
        {:error, _, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, _} -> []
      {:error, id, reason} -> [issue("#{path}.facts.#{id}.source.inputs", reason)]
    end
  end

  defp visit(id, facts, ancestors, done) do
    cond do
      MapSet.member?(done, id) ->
        {:ok, done}

      MapSet.member?(ancestors, id) ->
        {:error, id, "cyclic derivation"}

      true ->
        ancestors = MapSet.put(ancestors, id)
        inputs = Map.get(facts[id]["source"], "inputs", [])

        Enum.reduce_while(inputs, {:ok, done}, fn input, {:ok, visited} ->
          if Map.has_key?(facts, input) do
            case visit(input, facts, ancestors, visited) do
              {:ok, _} = ok -> {:cont, ok}
              error -> {:halt, error}
            end
          else
            {:halt, {:error, id, "unknown input #{input}"}}
          end
        end)
        |> case do
          {:ok, visited} -> {:ok, MapSet.put(visited, id)}
          error -> error
        end
    end
  end
end
